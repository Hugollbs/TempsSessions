import AppKit
import TempsSessionsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tracker: SessionTracker!
    private let hotkeys = HotkeyManager()
    private let widget = WidgetController()
    private var statusMenu: StatusMenuController?
    private var heartbeatTimer: Timer?
    private var absenceObservers: [NSObjectProtocol] = []

    /// Intervalle du « signe de vie » qui borne la perte de données en cas de plantage.
    private let heartbeatInterval: TimeInterval = 60

    func applicationDidFinishLaunching(_ notification: Notification) {
        let dataFolder = JSONFileStorage.defaultDirectory()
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
            failedShortcuts: { [weak self] in self?.hotkeys.failedLetters ?? [] },
            onStart: { [weak self] category in self?.start(category) },
            onStop: { [weak self] in self?.stop() })
        observeAbsence()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: heartbeatInterval, repeats: true) { [weak self] _ in
            // Le minuteur est planifié sur la boucle principale : on est bien sur le thread principal.
            MainActor.assumeIsolated { self?.tracker.heartbeat() }
        }
    }

    /// Quitter l'app termine la session : sinon elle resterait ouverte jusqu'au prochain lancement.
    func applicationWillTerminate(_ notification: Notification) {
        tracker?.stop()
    }

    // MARK: - Démarrage

    private func setUpTracker(dataFolder: URL) -> Bool {
        let storage = JSONFileStorage(directory: dataFolder)
        do {
            tracker = try SessionTracker(storage: storage)
        } catch {
            showAlert(title: "Impossible de lire les données",
                      message: "\(error.localizedDescription)\n\nDossier : \(dataFolder.path)")
            return false
        }
        tracker.onSaveError = { [weak self] error in self?.reportError("sauvegarde impossible : \(error)") }
        if let backup = storage.recoveredBackupURL {
            showAlert(title: "Fichier de données illisible",
                      message: "Il a été conservé ici, sans être effacé :\n\(backup.path)\n\nL'app repart avec un historique vide.")
        }
        return true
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
        widget.show(.make(for: change, now: Date()))
        statusMenu?.refresh()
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
        }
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
