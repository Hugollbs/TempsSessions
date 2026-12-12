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
    /// Horloge monotone (temps écoulé depuis le démarrage du Mac, hors veille). Contrairement à
    /// l'heure du Mac, elle ne saute jamais quand on change l'heure : c'est elle qui mesure les durées.
    /// Elle ne compte pas la veille : si la notification de veille était manquée, la veille ne serait
    /// pas comptée non plus (la session serait seulement placée un peu plus tôt dans la journée).
    private let uptime: () -> TimeInterval
    /// Valeur de l'horloge monotone au début de la session en cours. Gardée en mémoire seulement :
    /// une session ne survit jamais à l'app (elle est réparée au lancement suivant).
    private var currentStartUptime: TimeInterval?

    /// L'horloge est injectée (`now`) pour pouvoir tester sans attendre.
    /// `onSaveError` est passé dès l'init : la sauvegarde de la réparation après plantage
    /// (faite dans l'init) pourrait sinon échouer sans que personne ne le sache.
    public init(storage: SessionStorage, now: @escaping () -> Date = Date.init,
                uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                onSaveError: ((Error) -> Void)? = nil) throws {
        self.storage = storage
        self.now = now
        self.uptime = uptime
        self.onSaveError = onSaveError
        self.sessions = try storage.load()
        repairOpenSessions()
    }

    public var current: Session? { sessions.last(where: { $0.isRunning }) }

    /// Durée de la session en cours, mesurée comme à sa fermeture (horloge monotone) :
    /// le menu et le widget affichent ainsi la même valeur que celle qui sera enregistrée.
    public func currentElapsed() -> TimeInterval? {
        guard let session = current else { return nil }
        return measuredEnd(of: session, wallClock: now()).timeIntervalSince(session.start)
    }

    @discardableResult
    public func start(_ category: SessionCategory, task: TaskRef? = nil) -> TrackerChange {
        // Même catégorie mais autre étape de Project : c'est un vrai changement, la précédente se ferme.
        if let running = current, running.category == category, running.task == task {
            return .alreadyRunning(running)
        }
        let instant = now()
        let closed = closeCurrent(at: instant)
        // Le début suit l'heure du Mac telle qu'elle est maintenant. Si l'heure a reculé pendant la
        // session précédente, les deux peuvent se chevaucher, au plus de la durée du recul : c'est
        // borné, alors que repousser le début propageait une heure fausse à toutes les sessions.
        let session = Session(category: category, start: instant, task: task)
        currentStartUptime = uptime()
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

    /// Enregistre la réponse de fin de session (terminé / à reprendre). Sans effet si la session n'existe pas.
    public func setOutcome(_ outcome: SessionOutcome?, forSession id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].outcome = outcome
        persist()
    }

    /// Note que « terminé » est bien arrivé dans Project : on ne le renverra pas.
    public func markReported(sessionID id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].reportedToProject = true
        persist()
    }

    /// Note jusqu'où Project a reçu les heures de la session (la fin qui a été envoyée, pas la fin d'aujourd'hui :
    /// la session a pu avancer pendant l'envoi, et ce qui suit doit repartir).
    public func markSynced(sessionID id: UUID, until: Date) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].syncedUntil = until
        persist()
    }

    /// À appeler régulièrement : mémorise que l'app est vivante pendant la session en cours.
    public func heartbeat() {
        guard let index = sessions.lastIndex(where: { $0.isRunning }) else { return }
        sessions[index].lastSeen = measuredEnd(of: sessions[index], wallClock: now())
        persist()
    }

    // MARK: - Privé

    /// Ferme la session ouverte à « début + temps vraiment écoulé ».
    private func closeCurrent(at instant: Date) -> Session? {
        guard let index = sessions.lastIndex(where: { $0.isRunning }) else { return nil }
        let end = measuredEnd(of: sessions[index], wallClock: instant)
        sessions[index].end = end
        sessions[index].lastSeen = end
        currentStartUptime = nil
        return sessions[index]
    }

    /// « Début + temps écoulé selon l'horloge monotone » : juste même si l'heure du Mac a sauté
    /// en avant ou en arrière pendant la session. Sans repère monotone (cas qui ne devrait pas
    /// arriver), on retombe sur l'heure du Mac, jamais avant le début.
    private func measuredEnd(of session: Session, wallClock: Date) -> Date {
        guard let startUptime = currentStartUptime else { return max(session.start, wallClock) }
        return session.start.addingTimeInterval(max(0, uptime() - startUptime))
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
