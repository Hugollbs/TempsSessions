import Foundation

/// Ce qui s'est passé après une action, pour que l'interface (le widget) puisse réagir.
public enum TrackerChange: Equatable {
    /// `previous` est la session qui vient d'être fermée, s'il y en avait une.
    case started(Session, previous: Session?)
    case stopped(Session)
    case alreadyRunning(Session)
    case nothingToStop
}

/// Règle centrale : il n'y a jamais plus d'une session ouverte à la fois.
/// Démarrer une catégorie ferme la précédente ; arrêter ferme sans rien ouvrir.
public final class SessionTracker {
    public private(set) var sessions: [Session]
    /// Appelé si l'écriture sur disque échoue (le tracker continue en mémoire).
    public var onSaveError: ((Error) -> Void)?

    private let storage: SessionStorage
    private let now: () -> Date

    /// L'horloge est injectée (`now`) pour pouvoir tester sans attendre.
    /// `onSaveError` est passé dès l'init : la sauvegarde de la réparation après plantage
    /// (faite dans l'init) pourrait sinon échouer sans que personne ne le sache.
    public init(storage: SessionStorage, now: @escaping () -> Date = Date.init,
                onSaveError: ((Error) -> Void)? = nil) throws {
        self.storage = storage
        self.now = now
        self.onSaveError = onSaveError
        self.sessions = try storage.load()
        repairOpenSessions()
    }

    public var current: Session? { sessions.last(where: { $0.isRunning }) }

    @discardableResult
    public func start(_ category: SessionCategory) -> TrackerChange {
        if let running = current, running.category == category {
            return .alreadyRunning(running)
        }
        let instant = now()
        let closed = closeCurrent(at: instant)
        // Si l'horloge a reculé, la nouvelle session commence au plus tôt à la fin de la dernière :
        // deux sessions ne se chevauchent jamais (sinon le temps serait compté deux fois).
        let latestEnd = sessions.compactMap(\.end).max() ?? instant
        let session = Session(category: category, start: max(instant, latestEnd))
        sessions.append(session)
        persist()
        return .started(session, previous: closed)
    }

    @discardableResult
    public func stop() -> TrackerChange {
        guard let closed = closeCurrent(at: now()) else { return .nothingToStop }
        persist()
        return .stopped(closed)
    }

    /// À appeler régulièrement : mémorise que l'app est vivante pendant la session en cours.
    public func heartbeat() {
        guard let index = sessions.lastIndex(where: { $0.isRunning }) else { return }
        // `max` avec l'ancienne valeur : si l'horloge recule, le temps déjà vécu n'est pas effacé.
        sessions[index].lastSeen = max(sessions[index].lastSeen, now())
        persist()
    }

    // MARK: - Privé

    /// Ferme la session ouverte. La fin n'est jamais avant le dernier signe de vie (lui-même jamais
    /// avant le début), même si l'horloge recule.
    private func closeCurrent(at instant: Date) -> Session? {
        guard let index = sessions.lastIndex(where: { $0.isRunning }) else { return nil }
        let end = max(instant, sessions[index].lastSeen, sessions[index].start)
        sessions[index].end = end
        sessions[index].lastSeen = end
        return sessions[index]
    }

    /// Au lancement, une session encore ouverte vient d'un plantage ou d'une extinction :
    /// on la termine au dernier instant où l'app était vivante, pas à "maintenant"
    /// (sinon une nuit d'extinction compterait comme du temps passé).
    private func repairOpenSessions() {
        var changed = false
        for index in sessions.indices where sessions[index].isRunning {
            sessions[index].end = max(sessions[index].start, sessions[index].lastSeen)
            changed = true
        }
        if changed { persist() }
    }

    private func persist() {
        do { try storage.save(sessions) } catch { onSaveError?(error) }
    }
}
