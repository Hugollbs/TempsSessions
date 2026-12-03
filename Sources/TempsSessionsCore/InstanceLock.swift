import Foundation

/// Verrou de fichier pris par l'instance qui utilise un dossier de données.
/// Deux instances sur le même dossier se réécriraient mutuellement `sessions.json`
/// (la dernière gagne, des sessions seraient perdues) : la seconde doit refuser de démarrer.
///
/// Le système libère le verrou tout seul si le processus meurt, même par plantage.
public final class InstanceLock {
    private let descriptor: Int32

    /// Le verrou n'a pas pu être pris pour une autre raison qu'une seconde instance.
    public struct Failure: LocalizedError {
        public let reason: String
        public var errorDescription: String? { reason }
    }

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    /// Renvoie `nil` si une autre instance tient déjà le verrou.
    /// Lève `Failure` (ou l'erreur du système de fichiers) pour toute autre cause, pour que le
    /// message affiché soit le bon : un dossier inaccessible n'est pas « une app déjà lancée ».
    public static func acquire(directory: URL) throws -> InstanceLock? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent(".verrou").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            throw Failure(reason: "ouverture de \(path) impossible : \(String(cString: strerror(errno)))")
        }
        // LOCK_NB : ne pas attendre, échouer tout de suite si le verrou est pris.
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(fd)
            if code == EWOULDBLOCK { return nil }
            throw Failure(reason: "verrou impossible sur ce volume : \(String(cString: strerror(code)))")
        }
        return InstanceLock(descriptor: fd)
    }

    deinit {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
