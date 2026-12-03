import AppKit
import SwiftUI
import TempsSessionsCore

/// La fenêtre « Statistiques » : créée au premier affichage, puis réutilisée.
@MainActor
final class StatsWindowController: NSObject, NSWindowDelegate {
    private let model: StatsViewModel
    private var window: NSWindow?
    private var refreshTimer: Timer?

    /// Tant que la fenêtre est ouverte, la session en cours grandit : on recalcule régulièrement.
    private let refreshInterval: TimeInterval = 30

    init(sessionsProvider: @escaping () -> [Session]) {
        model = StatsViewModel(sessionsProvider: sessionsProvider)
        super.init()
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        model.refresh()
        startTimer()
        // App « accessory » (sans Dock) : il faut l'activer explicitement pour que la fenêtre passe devant.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Appelé quand une session démarre ou s'arrête.
    func refresh() {
        // Une fenêtre minimisée n'est pas « visible » mais doit rester à jour.
        guard let window, window.isVisible || window.isMiniaturized else { return }
        model.refresh()
    }

    func windowWillClose(_ notification: Notification) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - Privé

    private func startTimer() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Statistiques"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false // on la réutilise : fermer ne doit pas la détruire
        window.minSize = NSSize(width: 820, height: 600)
        window.delegate = self
        window.contentView = NSHostingView(rootView: StatsView(model: model, onClose: { [weak window] in
            window?.performClose(nil)
        }))
        window.setFrameAutosaveName("TempsSessionsStats")
        if !window.setFrameUsingName("TempsSessionsStats") { window.center() }
        return window
    }
}
