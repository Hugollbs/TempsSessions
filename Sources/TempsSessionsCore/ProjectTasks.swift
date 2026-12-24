import Foundation

/// Une proposition de l'overlay : le prochain pas d'un projet de Project.
public struct ProjectTask: Equatable, Identifiable {
    public let ref: TaskRef
    /// Heures par jour que ce projet demande aujourd'hui (sert à classer les propositions).
    public let demand: Double
    /// Couleur du projet dans Project (0xRRGGBB). `nil` si Project ne la donne pas (ancien serveur) :
    /// l'overlay garde alors la couleur de la catégorie.
    public let colorHex: UInt32?

    public var id: Int { ref.stepID }

    public init(ref: TaskRef, demand: Double, colorHex: UInt32? = nil) {
        self.ref = ref
        self.demand = demand
        self.colorHex = colorHex
    }
}

/// Lecture de la réponse de `GET /api/context` de Project. Pure : pas de réseau ici, donc testable.
public enum ProjectContext {
    // On ne décode que ce qu'on utilise : si Project ajoute d'autres champs, rien ne casse.
    private struct Context: Decodable { let projects: [Project] }
    private struct Project: Decodable {
        let id: Int
        let name: String
        let demand: Double?
        let color: String?
        let steps: [Step]?
    }
    private struct Step: Decodable {
        let id: Int
        let title: String
    }

    /// « #rrggbb » (comme Project l'écrit) vers 0xRRGGBB. `nil` si le texte n'a pas ce format.
    static func parseColor(_ text: String?) -> UInt32? {
        guard var hex = text, hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        guard hex.count == 6 else { return nil }
        return UInt32(hex, radix: 16)
    }

    /// Le prochain pas (première étape) de chaque projet, du plus exigeant au moins exigeant.
    /// Un projet sans étape n'a rien à proposer (une session s'attache à une étape) : il est ignoré.
    /// `limit` : `nil` = tous les projets.
    public static func tasks(from data: Data, limit: Int? = nil) throws -> [ProjectTask] {
        let context = try JSONDecoder().decode(Context.self, from: data)
        let tasks = context.projects.compactMap { project -> ProjectTask? in
            guard let first = project.steps?.first else { return nil }
            let ref = TaskRef(projectID: project.id, projectName: project.name,
                              stepID: first.id, stepTitle: first.title)
            return ProjectTask(ref: ref, demand: project.demand ?? 0, colorHex: parseColor(project.color))
        }
        // À demande égale, l'ordre alphabétique rend le classement stable d'un appel à l'autre.
        let sorted = tasks.sorted {
            $0.demand != $1.demand ? $0.demand > $1.demand : $0.ref.projectName.lowercased() < $1.ref.projectName.lowercased()
        }
        guard let limit else { return sorted }
        return Array(sorted.prefix(max(0, limit)))
    }
}

/// Le temps réellement passé, étape par étape.
public enum ProjectTime {
    /// Secondes passées par étape (clé : identifiant de l'étape dans Project), sessions en cours comprises.
    public static func perStep(_ sessions: [Session], now: Date) -> [Int: TimeInterval] {
        var totals: [Int: TimeInterval] = [:]
        for session in sessions {
            guard let task = session.task else { continue }
            totals[task.stepID, default: 0] += session.duration(at: now)
        }
        return totals
    }

    /// La dernière réponse donnée pour une étape (la plus récente l'emporte, une session sans réponse est ignorée).
    public static func lastOutcome(forStep stepID: Int, in sessions: [Session]) -> SessionOutcome? {
        sessions.last(where: { $0.task?.stepID == stepID && $0.outcome != nil })?.outcome
    }
}

extension ProjectTime {
    /// Les étapes dont la dernière réponse est « terminé » mais qui n'ont pas encore été envoyées à Project
    /// (plante était injoignable, par exemple). Une session par étape, la plus ancienne d'abord.
    /// Si Hugo a rouvert l'étape depuis (« à reprendre »), il n'y a plus rien à envoyer.
    public static func pendingReports(_ sessions: [Session]) -> [Session] {
        var lastAnswered: [Int: Session] = [:]
        for session in sessions {
            guard let task = session.task, session.outcome != nil else { continue }
            lastAnswered[task.stepID] = session
        }
        return lastAnswered.values
            .filter { $0.outcome == .done && $0.reportedToProject != true }
            .sorted { $0.start < $1.start }
    }
}

/// Le corps de `POST /api/proposals` quand Hugo termine une étape.
/// `auto_apply` : Project applique tout de suite une proposition faite seulement d'étapes terminées (et refuse
/// toute autre chose), donc l'étape est cochée sans passer par « Review ». Le jeton ne peut rien faire d'autre
/// du plan. Les heures passées sont dans le texte, pour que la trace soit lisible.
public enum ProposalBuilder {
    private struct Body: Encodable {
        let title: String
        let summary: String
        let ops: [Operation]
        let autoApply = true

        enum CodingKeys: String, CodingKey {
            case title, summary, ops
            case autoApply = "auto_apply"
        }
    }
    private struct Operation: Encodable {
        let op: String
        let why: String
        let step: Int
    }

    public static func doneStep(_ task: TaskRef, spent: TimeInterval) throws -> Data {
        let time = DurationFormat.short(spent)
        let why = "Marqué terminé depuis Temps Sessions (\(time) mesurées sur cette étape)."
        let body = Body(title: "\(task.projectName) : étape terminée",
                        summary: "« \(task.stepTitle) » est terminée : \(time) passées dessus.",
                        ops: [Operation(op: "done_step", why: why, step: task.stepID)])
        return try JSONEncoder().encode(body)
    }
}

extension ProjectTime {
    /// Les sessions dont Project n'a pas (ou plus) les bonnes heures : celles qui portent sur une étape, qui ont
    /// duré, et qu'on n'a pas encore envoyées jusqu'à leur fin actuelle. La plus ancienne d'abord.
    /// Une session sans étape n'appartient à aucun projet : elle reste chez toi, dans tes statistiques.
    /// On compare à la seconde, comme le fichier : une date relue du disque a perdu ses fractions.
    public static func pendingWork(_ sessions: [Session]) -> [Session] {
        func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded(.down)) }
        return sessions.filter { session in
            guard session.task != nil, seconds(session.reportedEnd) > seconds(session.start) else { return false }
            guard let synced = session.syncedUntil else { return true }
            return seconds(session.reportedEnd) > seconds(synced)
        }
        .sorted { $0.start < $1.start }
    }
}

/// Le corps de `PUT /api/work-sessions/{uuid}` : une période de travail sur une étape.
/// L'identifiant de la session sert de clé chez Project : renvoyer la même session la remplace au lieu de
/// l'ajouter, donc un réessai ou une session ouverte envoyée chaque minute ne compte jamais deux fois.
public enum WorkSessionBuilder {
    private struct Body: Encodable {
        let projectID: Int
        let stepID: Int
        let start: String
        let end: String

        enum CodingKeys: String, CodingKey {
            case projectID = "project_id", stepID = "step_id", start, end
        }
    }

    /// `nil` si la session n'a pas d'étape. `end` est la fin qu'on envoie (à rapporter ensuite à `markSynced`).
    public static func body(for session: Session) throws -> (data: Data, end: Date)? {
        guard let task = session.task else { return nil }
        let end = session.reportedEnd
        let body = Body(projectID: task.projectID, stepID: task.stepID, start: format(session.start), end: format(end))
        return (try JSONEncoder().encode(body), end)
    }

    /// RFC 3339 en UTC, à la seconde : le format que Project relit.
    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}
