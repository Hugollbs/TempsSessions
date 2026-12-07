import AppKit
import TempsSessionsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tracker: SessionTracker!
    private let hotkeys = HotkeyManager()
    private let widget = WidgetController()
    private var statusMenu: StatusMenuController?
    private var statsWindow: StatsWindowController?
    private var heartbeatTimer: Timer?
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
        let timer = Timer(timeInterval: heartbeatInterval, repeats: true) { [weak self] _ in
            // Le minuteur est planifié sur la boucle principale : on est bien sur le thread principal.
            MainActor.assumeIsolated { self?.tracker.heartbeat() }
        }
        // Mode .common : sinon le minuteur est suspendu tant qu'un menu de la barre est ouvert.
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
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

    private func start(_ category: SessionCategory) {
        didChange(tracker.start(category))
    }

    private func stop() {
        didChange(tracker.stop())
    }

    private func didChange(_ change: TrackerChange) {
        debugLog("changement : \(change)")
        widget.show(.make(for: change, now: Date(), runningElapsed: tracker.currentElapsed()))
        statusMenu?.refresh()
        statsWindow?.refresh()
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
