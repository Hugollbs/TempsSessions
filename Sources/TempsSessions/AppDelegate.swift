import AppKit
import SwiftUI
import TempsSessionsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tracker: SessionTracker!
    private let hotkeys = HotkeyManager()
    private let widget = WidgetController()
    private let overlay = OverlayController()
    private let projectClient = ProjectClient()
    /// Un seul envoi à Project à la fois : deux envois en parallèle pourraient poster deux fois la même étape.
    private var isReporting = false
    /// Un seul envoi d'heures à la fois : le battement d'une minute ne doit pas en lancer un second par-dessus.
    private var isSyncingWork = false
    /// Pourquoi les heures n'arrivent pas dans Project (réseau coupé…). `nil` : tout va bien, ou Project n'est pas configuré.
    private var workSyncProblem: String?
    private var statusMenu: StatusMenuController?
    private var statsWindow: StatsWindowController?
    private var heartbeatTimer: Timer?
    private var pomodoroTimer: Timer?
    /// Dernière pause annoncée : une pause conseillée n'est annoncée qu'une fois.
    private var lastAnnouncedBreak: BreakID?
    private let pomodoroCheckInterval: TimeInterval = 15
    private let breakSoundName = "Glass"
    private var absenceObservers: [NSObjectProtocol] = []
    /// Tenu pendant toute la vie de l'app : empêche une seconde instance d'écraser les données.
    private var instanceLock: InstanceLock?
    private var lastSaveError: String?

    /// Intervalle du « signe de vie » qui borne la perte de données en cas de plantage.
    private let heartbeatInterval: TimeInterval = 60
    private let defaultCategory: SessionCategory = .divertissement

    func applicationDidFinishLaunching(_ notification: Notification) {
        let dataFolder = JSONFileStorage.defaultDirectory()
        do {
            instanceLock = try InstanceLock.acquire(directory: dataFolder)
        } catch {
            showAlert(title: "Impossible d'utiliser le dossier des données",
                      message: "\(error.localizedDescription)\n\nDossier : \(dataFolder.path)")
            NSApp.terminate(nil)
            return
        }
        guard instanceLock != nil else {
            showAlert(title: "Temps Sessions est déjà lancée",
                      message: "Une autre instance utilise ce dossier de données :\n\(dataFolder.path)\n\nCette copie se ferme pour ne pas écraser l'historique.")
            NSApp.terminate(nil)
            return
        }
        guard setUpTracker(dataFolder: dataFolder) else {
            NSApp.terminate(nil)
            return
        }
        hotkeys.setBindings(makeBindings())
        if !hotkeys.failedLetters.isEmpty {
            reportError("raccourcis indisponibles : \(hotkeys.failedLetters.joined(separator: ", "))")
        }
        statusMenu = StatusMenuController(
            tracker: tracker, dataFolder: dataFolder,
            warnings: { [weak self] in self?.currentWarnings() ?? [] },
            onStart: { [weak self] category in self?.start(category) },
            onStop: { [weak self] in self?.stop() },
            onShowStats: { [weak self] in self?.statsWindow?.show() })
        statsWindow = StatsWindowController(sessionsProvider: { [weak self] in self?.tracker.sessions ?? [] })
        observeAbsence()
        sendPendingReports(announceFailure: false)
        sendPendingWork()
        let timer = Timer(timeInterval: heartbeatInterval, repeats: true) { [weak self] _ in
            // Le minuteur est planifié sur la boucle principale : on est bien sur le thread principal.
            MainActor.assumeIsolated {
                self?.tracker.heartbeat()
                self?.sendPendingWork()
            }
        }
        // Mode .common : sinon le minuteur est suspendu tant qu'un menu de la barre est ouvert.
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
        let pomodoro = Timer(timeInterval: pomodoroCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPomodoro() }
        }
        RunLoop.main.add(pomodoro, forMode: .common)
        pomodoroTimer = pomodoro
        // Rien n'est en cours au lancement (une session laissée par un plantage vient d'être fermée) :
        // Divertissement sert de catégorie par défaut. ⌃⌥S l'arrête ensuite normalement.
        if tracker.current == nil { start(defaultCategory) }
    }

    /// Quitter l'app termine la session : sinon elle resterait ouverte jusqu'au prochain lancement.
    func applicationWillTerminate(_ notification: Notification) {
        tracker?.stop()
    }

    // MARK: - Démarrage

    private func setUpTracker(dataFolder: URL) -> Bool {
        let storage = JSONFileStorage(directory: dataFolder)
        backUpBeforeFirstUse(of: storage)
        do {
            tracker = try SessionTracker(storage: storage, onSaveError: { [weak self] error in
                self?.noteSaveError(error)
            })
        } catch {
            showAlert(title: "Impossible d'ouvrir les données",
                      message: "\(error.localizedDescription)\n\nDossier : \(dataFolder.path)")
            return false
        }
        if let backup = storage.recoveredBackupURL {
            showAlert(title: "Fichier de données illisible",
                      message: "Il a été conservé ici, sans être effacé :\n\(backup.path)\n\nL'app repart avec un historique vide.")
        }
        return true
    }

    /// Au premier lancement d'une nouvelle version, garde une copie de l'historique tel qu'il était.
    /// Sans bundle (`swift run`), la version vaut « dev ».
    private func backUpBeforeFirstUse(of storage: JSONFileStorage) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        do {
            if let copy = try storage.backupIfNeeded(version: version) {
                debugLog("copie de sécurité créée : \(copy.path)")
            }
        } catch {
            // Ne bloque pas le lancement, mais l'utilisateur doit le savoir : l'avertissement est dans le menu.
            lastSaveError = "copie de sécurité impossible (\(error.localizedDescription))"
            reportError("copie de sécurité impossible : \(error)")
        }
    }

    private func makeBindings() -> [HotkeyManager.Binding] {
        var bindings = SessionCategory.allCases.map { category in
            HotkeyManager.Binding(letter: category.shortcutLetter) { [weak self] in self?.start(category) }
        }
        bindings.append(HotkeyManager.Binding(letter: stopShortcutLetter) { [weak self] in self?.stop() })
        return bindings
    }

    // MARK: - Actions (raccourcis et menu passent par les mêmes deux méthodes)

    /// `.project` sans tâche n'a pas de sens : ⌃⌥T (ou le menu) ouvre alors le panneau de choix.
    private func start(_ category: SessionCategory, task: TaskRef? = nil) {
        if category == .project, task == nil {
            toggleTaskOverlay()
            return
        }
        didChange(tracker.start(category, task: task))
    }

    private func stop() {
        didChange(tracker.stop())
    }

    /// Annonce la pause conseillée (capsule + son) au passage à 50 min de travail cumulé.
    private func checkPomodoro() {
        guard let state = Pomodoro.state(sessions: tracker.sessions, runningElapsed: tracker.currentElapsed()),
              let breakID = state.breakID, breakID != lastAnnouncedBreak else { return }
        lastAnnouncedBreak = breakID
        widget.show(.pomodoroBreak(workedFor: Pomodoro.workDuration))
        // Si le son est introuvable, le bip système évite une alerte muette.
        if let sound = NSSound(named: NSSound.Name(breakSoundName)) { sound.play() } else { NSSound.beep() }
        statusMenu?.refresh()
    }

    private func didChange(_ change: TrackerChange) {
        debugLog("changement : \(change)")
        widget.show(.make(for: change, now: Date(), runningElapsed: tracker.currentElapsed()))
        statusMenu?.refresh()
        statsWindow?.refresh()
        askOutcomeIfNeeded(after: change)
        sendPendingWork()
    }

    // MARK: - Project : choix de la tâche, fin de session

    private func toggleTaskOverlay() {
        if overlay.isShowing {
            overlay.hide()
            return
        }
        sendPendingReports(announceFailure: false)
        overlay.showTasks(load: { [projectClient] in try await projectClient.tasks() },
                          sessions: { [weak self] in self?.tracker.sessions ?? [] },
                          // Les étapes de Project sont des cours N7 : la session compte dans N7, l'étape reste enregistrée.
                          onPick: { [weak self] task in self?.start(.n7, task: task) })
    }

    /// Quand tu arrêtes ou changes d'activité depuis une étape de Project : « terminé » ou « à reprendre » ?
    /// Pas quand la session se ferme toute seule (veille, écran verrouillé) : tu n'es pas là pour répondre.
    private func askOutcomeIfNeeded(after change: TrackerChange) {
        let closed: Session?
        switch change {
        case let .started(_, previous): closed = previous
        case let .stopped(session): closed = session
        case .alreadyRunning, .nothingToStop: closed = nil
        }
        guard let closed, let task = closed.task else { return }
        let spent = ProjectTime.perStep(tracker.sessions, now: Date())[task.stepID] ?? closed.duration(at: Date())
        overlay.askOutcome(for: closed, spent: spent) { [weak self] outcome in
            self?.record(outcome, for: closed)
        }
    }

    /// Sans réponse (esc, délai écoulé), rien n'est enregistré : l'étape reste simplement à faire.
    private func record(_ outcome: SessionOutcome?, for session: Session) {
        guard let outcome else { return }
        tracker.setOutcome(outcome, forSession: session.id)
        statusMenu?.refresh()
        if outcome == .done { sendPendingReports(announceFailure: true) }
    }

    /// Envoie à Project les étapes terminées qui n'y sont pas encore. Si plante est injoignable, rien n'est perdu :
    /// la réponse est gardée dans la session, et l'envoi est retenté au prochain lancement ou à la prochaine ouverture du panneau.
    private func sendPendingReports(announceFailure: Bool) {
        guard !isReporting else { return }
        let pending = ProjectTime.pendingReports(tracker.sessions)
        guard !pending.isEmpty else { return }
        isReporting = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isReporting = false }
            for session in pending {
                guard let task = session.task else { continue }
                let spent = ProjectTime.perStep(self.tracker.sessions, now: Date())[task.stepID] ?? 0
                do {
                    let applied = try await self.projectClient.sendDone(task, spent: spent)
                    self.tracker.markReported(sessionID: session.id)
                    // Si Project n'a pas pu l'appliquer, la proposition attend dans Review comme avant.
                    self.widget.show(WidgetContent(title: applied ? "Étape cochée dans Project" : "Envoyé à Project",
                                                   subtitle: applied ? task.stepTitle : "\(task.stepTitle) · à valider là-bas",
                                                   tint: Color(hex: SessionCategory.project.colorHex), isActive: false))
                } catch let failure as ProjectClient.Failure where failure.isPermanent {
                    // L'étape n'existe plus dans Project : la renvoyer ne changerait rien, on arrête de réessayer.
                    self.reportError("« terminé » refusé par Project (\(failure.localizedDescription)), abandonné")
                    self.tracker.markReported(sessionID: session.id)
                    self.widget.show(WidgetContent(title: "Étape introuvable dans Project", subtitle: task.stepTitle,
                                                   tint: .orange, isActive: false))
                } catch {
                    self.reportError("envoi à Project impossible : \(error.localizedDescription)")
                    if announceFailure {
                        self.widget.show(WidgetContent(title: "Project injoignable", subtitle: "« terminé » sera renvoyé plus tard",
                                                       tint: .orange, isActive: false))
                    }
                    return
                }
            }
        }
    }

    // MARK: - Project : les heures travaillées

    /// Envoie à Project les heures des sessions faites sur une étape (la session en cours comprise, jusqu'à son
    /// dernier signe de vie). Sans Project, sans réseau ou sans jeton, l'app marche exactement comme avant :
    /// rien n'est perdu, les heures restent dans les sessions et partent dès que c'est possible.
    private func sendPendingWork() {
        guard !isSyncingWork else { return }
        let pending = ProjectTime.pendingWork(tracker.sessions)
        guard !pending.isEmpty else {
            workSyncProblem = nil
            return
        }
        isSyncingWork = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSyncingWork = false; self.statusMenu?.refresh() }
            for session in pending {
                do {
                    if let sent = try await self.projectClient.sendWork(session) {
                        self.tracker.markSynced(sessionID: session.id, until: sent)
                    }
                    self.workSyncProblem = nil
                } catch let failure as ProjectClient.Failure where failure.isPermanent {
                    // Le projet n'existe plus ou Project refuse ces données (une session de plus de 24 h, par exemple) :
                    // réessayer ne changerait rien. « Envoyée jusqu'à la fin des temps » = on n'y revient jamais,
                    // même si la session en cours continue d'avancer (sinon elle serait refusée à chaque minute).
                    self.reportError("heures refusées par Project (\(failure.localizedDescription)), session ignorée")
                    self.tracker.markSynced(sessionID: session.id, until: .distantFuture)
                } catch ProjectClient.Failure.notConfigured {
                    // Pas de Project sur ce Mac : usage autonome, rien à signaler.
                    self.workSyncProblem = nil
                    return
                } catch {
                    self.workSyncProblem = error.localizedDescription
                    return
                }
            }
        }
    }

    // MARK: - Absence : veille, écran éteint, verrouillage

    /// Quand tu n'es plus devant le Mac, la session se ferme à cet instant.
    /// Elle ne reprend pas toute seule au retour : tu relances la catégorie avec ton raccourci.
    private func observeAbsence() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let events: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (distributed, Notification.Name("com.apple.screenIsLocked")),
            (distributed, Notification.Name("com.apple.screensaver.didstart")),
        ]
        for (center, name) in events {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.closeBecauseAway(reason: name.rawValue) }
            }
            absenceObservers.append(observer)
        }
    }

    private func closeBecauseAway(reason: String) {
        let change = tracker.stop()
        if case .stopped = change {
            debugLog("session fermée (absence : \(reason))")
            statusMenu?.refresh()
            statsWindow?.refresh()
            sendPendingWork()
        }
    }

    // MARK: - Avertissements visibles dans le menu

    /// Une app de barre de menus n'a pas de console : ce qui va mal doit apparaître dans le menu.
    private func currentWarnings() -> [String] {
        var warnings: [String] = []
        if !hotkeys.failedLetters.isEmpty {
            warnings.append("Raccourcis indisponibles : \(hotkeys.failedLetters.joined(separator: ", "))")
        }
        if let lastSaveError {
            warnings.append("Sauvegarde impossible : \(lastSaveError)")
        }
        if let workSyncProblem {
            warnings.append("Heures non envoyées à Project : \(workSyncProblem)")
        }
        return warnings
    }

    private func noteSaveError(_ error: Error) {
        lastSaveError = error.localizedDescription
        reportError("sauvegarde impossible : \(error)")
    }

    // MARK: - Utilitaires

    private func reportError(_ text: String) {
        FileHandle.standardError.write(Data("[TempsSessions] \(text)\n".utf8))
    }

    private func debugLog(_ text: String) {
        guard ProcessInfo.processInfo.environment["TEMPS_DEBUG"] != nil else { return }
        FileHandle.standardError.write(Data("[TempsSessions] \(text)\n".utf8))
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
