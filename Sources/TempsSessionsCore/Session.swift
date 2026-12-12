import Foundation

/// L'étape de Project sur laquelle porte une session. On garde le nom et le titre tels qu'ils étaient :
/// ils restent lisibles même si l'étape disparaît ensuite de Project.
public struct TaskRef: Codable, Equatable {
    public let projectID: Int
    public let projectName: String
    public let stepID: Int
    public let stepTitle: String

    public init(projectID: Int, projectName: String, stepID: Int, stepTitle: String) {
        self.projectID = projectID
        self.projectName = projectName
        self.stepID = stepID
        self.stepTitle = stepTitle
    }
}

/// Ce que Hugo dit à la fin d'une session sur une étape. Absent = pas de réponse (l'étape reste à faire).
public enum SessionOutcome: String, Codable {
    case done
    case toResume
}

/// Une période passée dans une catégorie. `end == nil` tant qu'elle est en cours.
public struct Session: Codable, Equatable, Identifiable {
    public let id: UUID
    public let category: SessionCategory
    public let start: Date
    public var end: Date?
    /// Dernier instant où l'app était vivante pendant cette session.
    /// Sert à réparer une session restée ouverte après un plantage ou une extinction.
    public var lastSeen: Date
    /// Étape de Project, pour la catégorie `project`. Optionnel : les anciens fichiers n'ont pas ce champ.
    public var task: TaskRef?
    public var outcome: SessionOutcome?
    /// `true` quand « terminé » a été envoyé à Project (sous forme de proposition).
    public var reportedToProject: Bool?

    public init(id: UUID = UUID(), category: SessionCategory, start: Date, end: Date? = nil, lastSeen: Date? = nil,
                task: TaskRef? = nil) {
        self.id = id
        self.category = category
        self.start = start
        self.end = end
        self.lastSeen = lastSeen ?? start
        self.task = task
    }

    /// Ce qu'on affiche pour désigner la session : l'étape si elle en a une, sinon la catégorie.
    public var title: String { task?.stepTitle ?? category.displayName }

    public var isRunning: Bool { end == nil }

    public func duration(at now: Date) -> TimeInterval {
        max(0, (end ?? now).timeIntervalSince(start))
    }
}
