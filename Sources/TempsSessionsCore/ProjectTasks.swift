import Foundation

/// Une proposition de l'overlay : le prochain pas d'un projet de Project.
public struct ProjectTask: Equatable, Identifiable {
    public let ref: TaskRef
    /// Heures par jour que ce projet demande aujourd'hui (sert à classer les propositions).
    public let demand: Double

    public var id: Int { ref.stepID }

    public init(ref: TaskRef, demand: Double) {
        self.ref = ref
        self.demand = demand
    }
}

/// Lecture de la réponse de `GET /api/context` de Project. Pure : pas de réseau ici, donc testable.
public enum ProjectContext {
    public static let defaultLimit = 8

    // On ne décode que ce qu'on utilise : si Project ajoute d'autres champs, rien ne casse.
    private struct Context: Decodable { let projects: [Project] }
    private struct Project: Decodable {
        let id: Int
        let name: String
        let demand: Double?
        let steps: [Step]?
    }
    private struct Step: Decodable {
        let id: Int
        let title: String
    }

    /// Le prochain pas (première étape) de chaque projet, du plus exigeant au moins exigeant.
    /// Un projet sans étape n'a rien à proposer : il est ignoré.
    public static func tasks(from data: Data, limit: Int = defaultLimit) throws -> [ProjectTask] {
        let context = try JSONDecoder().decode(Context.self, from: data)
        let tasks = context.projects.compactMap { project -> ProjectTask? in
            guard let first = project.steps?.first else { return nil }
            let ref = TaskRef(projectID: project.id, projectName: project.name,
                              stepID: first.id, stepTitle: first.title)
            return ProjectTask(ref: ref, demand: project.demand ?? 0)
        }
        // À demande égale, l'ordre alphabétique rend le classement stable d'un appel à l'autre.
        let sorted = tasks.sorted {
            $0.demand != $1.demand ? $0.demand > $1.demand : $0.ref.projectName.lowercased() < $1.ref.projectName.lowercased()
        }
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
/// Project ne laisse pas ce jeton modifier le plan directement : l'étape est cochée quand Hugo
/// valide la proposition dans l'app. Les heures passées sont dans le texte, pour qu'il les voie.
public enum ProposalBuilder {
    private struct Body: Encodable {
        let title: String
        let summary: String
        let ops: [Operation]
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
