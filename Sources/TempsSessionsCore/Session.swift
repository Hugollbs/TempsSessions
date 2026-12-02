import Foundation

/// Une période passée dans une catégorie. `end == nil` tant qu'elle est en cours.
public struct Session: Codable, Equatable, Identifiable {
    public let id: UUID
    public let category: SessionCategory
    public let start: Date
    public var end: Date?
    /// Dernier instant où l'app était vivante pendant cette session.
    /// Sert à réparer une session restée ouverte après un plantage ou une extinction.
    public var lastSeen: Date

    public init(id: UUID = UUID(), category: SessionCategory, start: Date, end: Date? = nil, lastSeen: Date? = nil) {
        self.id = id
        self.category = category
        self.start = start
        self.end = end
        self.lastSeen = lastSeen ?? start
    }

    public var isRunning: Bool { end == nil }

    public func duration(at now: Date) -> TimeInterval {
        max(0, (end ?? now).timeIntervalSince(start))
    }
}
