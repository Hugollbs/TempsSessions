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
    /// Nombre de sessions d'une ancienne catégorie converties au dernier `load()` (0 la plupart du temps).
    public private(set) var migratedSessionCount = 0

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
        migratedSessionCount = 0
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        do {
            let sessions = try Self.makeDecoder().decode([Session].self, from: data)
            migratedSessionCount = Self.countLegacyCategories(in: data)
            if migratedSessionCount > 0 {
                // Le fichier est réécrit avec les nouvelles catégories. L'original reste dans
                // `sauvegardes/` (copie faite au lancement, avant ce chargement).
                try save(sessions)
            }
            return sessions
        } catch {
            // Fichier corrompu : on ne l'écrase jamais, on le garde à côté et on repart de zéro.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("sessions.illisible-\(stamp).json")
            try FileManager.default.moveItem(at: fileURL, to: backup)
            recoveredBackupURL = backup
            return []
        }
    }

    /// Compte les sessions écrites avec une catégorie qui n'existe plus.
    private static func countLegacyCategories(in data: Data) -> Int {
        guard let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return 0 }
        return items.filter { item in
            guard let raw = item["category"] as? String else { return false }
            return SessionCategory.legacyAliases[raw] != nil
        }.count
    }

    public func save(_ sessions: [Session]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(sessions)
        // `.atomic` écrit dans un fichier temporaire puis le renomme : jamais de fichier à moitié écrit.
        try data.write(to: fileURL, options: .atomic)
    }

    /// Copie `sessions.json` dans `sauvegardes/sessions-v<version>.json`, une seule fois par version.
    ///
    /// À appeler au lancement, AVANT de charger les données : la première fois qu'une nouvelle
    /// version de l'app tourne, elle garde l'historique tel que la version précédente l'a laissé.
    /// Si un futur changement de format abîme le fichier, la copie permet de le retrouver.
    /// Renvoie l'adresse de la copie créée, ou `nil` s'il n'y avait rien à copier ou si elle existait déjà.
    @discardableResult
    public func backupIfNeeded(version: String) throws -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }

        let folder = fileURL.deletingLastPathComponent().appendingPathComponent("sauvegardes", isDirectory: true)
        let destination = folder.appendingPathComponent("sessions-v\(Self.safeFileComponent(version)).json")
        // Jamais d'écrasement : la première copie d'une version est la plus fidèle à l'état de départ.
        guard !fileManager.fileExists(atPath: destination.path) else { return nil }

        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try fileManager.copyItem(at: fileURL, to: destination)
        return destination
    }

    /// Ne garde que des caractères sûrs : un numéro de version ne doit jamais pouvoir sortir du dossier (`../`).
    private static func safeFileComponent(_ text: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        let cleaned = String(text.map { allowed.contains($0) ? $0 : "_" })
        return cleaned.isEmpty ? "inconnue" : cleaned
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
