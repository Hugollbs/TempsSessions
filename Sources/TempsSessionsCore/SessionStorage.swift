import Foundation

/// Où sont conservées les sessions. Un protocole permet de tester le tracker sans disque.
public protocol SessionStorage {
    func load() throws -> [Session]
    func save(_ sessions: [Session]) throws
}

/// Stockage dans un fichier JSON lisible (`sessions.json`).
public final class JSONFileStorage: SessionStorage {
    public let fileURL: URL
    /// Renseigné si un fichier illisible a été mis de côté au dernier `load()`.
    public private(set) var recoveredBackupURL: URL?

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent("sessions.json")
    }

    /// `TEMPS_DATA_DIR` permet d'utiliser un dossier de test sans toucher aux vraies données.
    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let override = environment["TEMPS_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("TempsSessions", isDirectory: true)
    }

    public func load() throws -> [Session] {
        recoveredBackupURL = nil
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        do {
            return try Self.makeDecoder().decode([Session].self, from: data)
        } catch {
            // Fichier corrompu : on ne l'écrase jamais, on le garde à côté et on repart de zéro.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("sessions.illisible-\(stamp).json")
            try FileManager.default.moveItem(at: fileURL, to: backup)
            recoveredBackupURL = backup
            return []
        }
    }

    public func save(_ sessions: [Session]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(sessions)
        // `.atomic` écrit dans un fichier temporaire puis le renomme : jamais de fichier à moitié écrit.
        try data.write(to: fileURL, options: .atomic)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
