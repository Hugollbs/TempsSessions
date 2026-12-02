import AppKit
import TempsSessionsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tracker: SessionTracker!
    private let hotkeys = HotkeyManager()
    private let widget = WidgetController()
    private var heartbeatTimer: Timer?

    /// Intervalle du « signe de vie » qui borne la perte de données en cas de plantage.
    private let heartbeatInterval: TimeInterval = 60

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard setUpTracker() else {
            NSApp.terminate(nil)
            return
        }
        hotkeys.setBindings(makeBindings())
        if !hotkeys.failedLetters.isEmpty {
            reportError("raccourcis indisponibles : \(hotkeys.failedLetters.joined(separator: ", "))")
        }
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: heartbeatInterval, repeats: true) { [weak self] _ in
            // Le minuteur est planifié sur la boucle principale : on est bien sur le thread principal.
            MainActor.assumeIsolated { self?.tracker.heartbeat() }
        }
    }

    // MARK: - Démarrage

    private func setUpTracker() -> Bool {
        let storage = JSONFileStorage(directory: JSONFileStorage.defaultDirectory())
        do {
            tracker = try SessionTracker(storage: storage)
        } catch {
            showAlert(title: "Impossible de lire les données",
                      message: "\(error.localizedDescription)\n\nDossier : \(storage.fileURL.deletingLastPathComponent().path)")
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
        var bindings = Category.allCases.map { category in
            HotkeyManager.Binding(letter: category.shortcutLetter) { [weak self] in
                self?.didChange(self?.tracker.start(category))
            }
        }
        bindings.append(HotkeyManager.Binding(letter: stopShortcutLetter) { [weak self] in
            self?.didChange(self?.tracker.stop())
        })
        return bindings
    }

    // MARK: - Réactions aux changements

    private func didChange(_ change: TrackerChange?) {
        guard let change else { return }
        debugLog("changement : \(change)")
        widget.show(.make(for: change, now: Date()))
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
