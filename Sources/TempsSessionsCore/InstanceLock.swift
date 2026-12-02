import Foundation

/// Verrou de fichier pris par l'instance qui utilise un dossier de données.
/// Deux instances sur le même dossier se réécriraient mutuellement `sessions.json`
/// (la dernière gagne, des sessions seraient perdues) : la seconde doit refuser de démarrer.
///
/// Le système libère le verrou tout seul si le processus meurt, même par plantage.
public final class InstanceLock {
    private let descriptor: Int32

    /// `nil` si une autre instance tient déjà le verrou (ou si le fichier est inaccessible).
    public init?(directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let path = directory.appendingPathComponent(".verrou").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        // LOCK_NB : ne pas attendre, échouer tout de suite si le verrou est pris.
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        descriptor = fd
    }

    deinit {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
