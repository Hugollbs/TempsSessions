import AppKit
import SwiftUI

/// Affiche la capsule en haut à droite de l'écran, quelques secondes, sans voler le focus.
@MainActor
final class WidgetController {
    private let model = WidgetModel()
    private lazy var panel = makePanel()

    /// Durée d'affichage, puis durée de l'animation de sortie avant de retirer la fenêtre.
    private let holdDuration: TimeInterval = 2.4
    private let exitDuration: TimeInterval = 0.35

    /// Chaque affichage incrémente ce compteur : un minuteur de masquage plus ancien
    /// que le dernier affichage est ignoré (sinon il couperait le widget qui vient d'être rafraîchi).
    private var generation = 0

    func show(_ content: WidgetContent) {
        generation += 1
        let current = generation

        positionPanel()
        model.content = content
        restartProgress(generation: current)
        panel.orderFrontRegardless()
        if !model.isVisible {
            // La vue doit d'abord être rendue à l'état masqué, sinon l'animation d'entrée
            // est sautée (surtout au tout premier affichage, quand la fenêtre vient d'être créée).
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                self.model.isVisible = true
            }
        }
        announce(content)

        DispatchQueue.main.asyncAfter(deadline: .now() + holdDuration) { [weak self] in
            self?.hide(generation: current)
        }
    }

    // MARK: - Privé

    private func hide(generation expected: Int) {
        guard generation == expected else { return }
        model.isVisible = false
        DispatchQueue.main.asyncAfter(deadline: .now() + exitDuration) { [weak self] in
            guard let self, self.generation == expected else { return }
            self.panel.orderOut(nil)
        }
    }

    /// La barre repart pleine sans animation, puis se vide en `holdDuration`.
    private func restartProgress(generation expected: Int) {
        withTransaction(Transaction(animation: nil)) { model.progress = 1 }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == expected else { return }
            withAnimation(.linear(duration: self.holdDuration)) { self.model.progress = 0 }
        }
    }

    /// Place la fenêtre contre le coin haut-droit de l'écran où se trouve le curseur,
    /// juste sous la barre de menus (`visibleFrame` l'exclut).
    private func positionPanel() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = WidgetLayout.panelSize
        panel.setFrame(NSRect(x: area.maxX - size.width, y: area.maxY - size.height,
                              width: size.width, height: size.height), display: false)
    }

    private func announce(_ content: WidgetContent) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: content.announcement])
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: WidgetLayout.panelSize),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        // Visible sur tous les bureaux et par-dessus les apps en plein écran.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // l'ombre est dessinée par la vue, aux bords arrondis
        panel.ignoresMouseEvents = true // les clics traversent le widget
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: WidgetRootView(model: model))
        return panel
    }
}
