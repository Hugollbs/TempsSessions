import AppKit
import SwiftUI
import TempsSessionsCore

/// Fenêtre sans bordure qui reçoit le clavier SANS activer l'app (comme Spotlight) : l'app au premier plan
/// reste celle où tu travailles, et le clavier lui revient dès que le panneau se ferme.
private final class OverlayPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
}

/// Le panneau en haut à droite : choix de la tâche (⌃⌥T) et question de fin de session.
@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private lazy var panel = makePanel()

    /// Ce qui se passe quand on valide : l'index de la ligne, ou `nil` si le panneau est fermé sans choix.
    private var choose: ((Int?) -> Void)?
    /// Chaque affichage incrémente ce compteur : une réponse réseau qui arrive après la fermeture est ignorée.
    private var generation = 0
    private var idleTimer: Timer?
    private var idleDuration: TimeInterval = 30
    private var resignObserver: NSObjectProtocol?

    private var cachedTasks: [ProjectTask]?
    private var currentTasks: [ProjectTask] = []

    private let tasksIdle: TimeInterval = 30
    private let outcomeIdle: TimeInterval = 20

    var isShowing: Bool { panel.isVisible }

    // MARK: - Choix de la tâche

    func showTasks(load: @escaping () async throws -> [ProjectTask],
                   sessions: @escaping () -> [Session],
                   onPick: @escaping (TaskRef) -> Void) {
        generation += 1
        let current = generation
        currentTasks = cachedTasks ?? []
        if cachedTasks == nil {
            model.show(title: "Project", subtitle: "Que fais-tu ?", state: .loading, footer: Self.tasksFooter)
        } else {
            renderTasks(sessions(), note: nil)
        }
        choose = { [weak self] index in
            guard let self, let index, self.currentTasks.indices.contains(index) else { return }
            onPick(self.currentTasks[index].ref)
        }
        present(idle: tasksIdle)

        Task { [weak self] in
            do {
                let loaded = try await load()
                guard let self, self.generation == current else { return }
                self.cachedTasks = loaded
                self.currentTasks = loaded
                self.renderTasks(sessions(), note: nil)
            } catch {
                guard let self, self.generation == current else { return }
                if self.cachedTasks != nil {
                    self.renderTasks(sessions(), note: "hors ligne : dernière liste connue")
                } else {
                    self.model.show(title: "Project", subtitle: nil, state: .message(error.localizedDescription),
                                    footer: "esc fermer")
                    self.layout()
                }
            }
        }
    }

    // MARK: - Fin de session

    /// « Où en est cette étape ? » `onAnswer` reçoit `nil` si le panneau est fermé sans réponse.
    func askOutcome(for session: Session, spent: TimeInterval, onAnswer: @escaping (SessionOutcome?) -> Void) {
        guard let task = session.task else { return }
        generation += 1
        let rows = [
            OverlayRow(id: "done", title: "Terminé", subtitle: "Coche l'étape dans Project (à valider là-bas)",
                       trailing: nil, symbol: "checkmark.circle.fill", tint: Color(hex: 0x30D158)),
            OverlayRow(id: "resume", title: "À reprendre", subtitle: "Elle reste en tête la prochaine fois",
                       trailing: nil, symbol: "arrow.clockwise.circle.fill", tint: Color(hex: SessionCategory.project.colorHex)),
        ]
        // « À reprendre » est présélectionné : un ⏎ distrait ne doit pas déclarer une étape finie.
        model.show(title: task.stepTitle,
                   subtitle: "\(task.projectName) · \(DurationFormat.short(spent)) sur cette étape",
                   state: .rows(rows), footer: "↑↓ choisir · ⏎ valider · esc ignorer", selected: 1)
        choose = { index in
            switch index {
            case 0: onAnswer(.done)
            case 1: onAnswer(.toResume)
            default: onAnswer(nil)
            }
        }
        present(idle: outcomeIdle)
    }

    func hide() { resolve(nil) }

    // MARK: - Privé

    private static let tasksFooter = "↑↓ choisir · ⏎ lancer · esc fermer"

    private func renderTasks(_ sessions: [Session], note: String?) {
        guard !currentTasks.isEmpty else {
            model.show(title: "Project", subtitle: nil, state: .message("Aucune étape à faire dans Project"),
                       footer: "esc fermer")
            layout()
            return
        }
        let spent = ProjectTime.perStep(sessions, now: Date())
        let running = sessions.last(where: { $0.isRunning })?.task?.stepID
        var toResume: Int?
        let rows = currentTasks.enumerated().map { index, task -> OverlayRow in
            let step = task.ref.stepID
            var parts = [task.ref.projectName]
            if let time = spent[step], time >= 60 { parts.append("déjà \(DurationFormat.short(time))") }
            // Chaque projet a sa couleur dans Project ; sans elle (ancien serveur), la couleur de la catégorie.
            let project = Color(hex: task.colorHex ?? SessionCategory.project.colorHex)
            var symbol = "circle"
            var tint = project
            if running == step {
                symbol = "play.fill"
            }
            switch ProjectTime.lastOutcome(forStep: step, in: sessions) {
            case .done:
                parts.append("terminé, à valider dans Project")
                symbol = "checkmark.circle.fill"
                tint = Color(hex: 0x30D158)
            case .toResume:
                parts.append("à reprendre")
                if running != step { symbol = "arrow.clockwise.circle.fill" }
                if toResume == nil { toResume = index }
            case nil:
                break
            }
            return OverlayRow(id: "\(step)", title: task.ref.stepTitle, subtitle: parts.joined(separator: " · "),
                              trailing: Self.demandText(task.demand), symbol: symbol, tint: tint, accent: project)
        }
        // Une étape laissée « à reprendre » est présélectionnée : c'est la suite logique.
        model.show(title: "Project", subtitle: note ?? "Que fais-tu ?", state: .rows(rows),
                   footer: Self.tasksFooter, selected: toResume ?? 0)
        layout()
    }

    private static func demandText(_ hoursPerDay: Double) -> String? {
        guard hoursPerDay > 0 else { return nil }
        return "\(hoursPerDay.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))) h/j"
    }

    private func present(idle: TimeInterval) {
        layout()
        panel.makeKeyAndOrderFront(nil)
        idleDuration = idle
        restartIdleTimer()
    }

    private func resolve(_ index: Int?) {
        // Le gestionnaire est retiré AVANT de fermer : il ne peut partir qu'une fois, même si le panneau
        // perd le focus pendant la fermeture. Et il peut ouvrir un nouveau panneau (question de fin de session).
        let handler = choose
        choose = nil
        idleTimer?.invalidate()
        generation += 1
        panel.orderOut(nil)
        handler?(index)
    }

    private func restartIdleTimer() {
        idleTimer?.invalidate()
        let timer = Timer(timeInterval: idleDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        restartIdleTimer()
        switch event.keyCode {
        case 126: model.cursor.moveUp()
        case 125: model.cursor.moveDown()
        case 36, 76: resolve(model.rowCount > 0 ? model.cursor.index : nil) // ⏎ et ⏎ du pavé numérique
        case 53: resolve(nil) // esc
        default: break
        }
        return true // les autres touches sont absorbées : pas de « bip » système
    }

    /// Place la fenêtre contre le coin haut-droit de l'écran où se trouve le curseur, sous la barre de menus.
    private func layout() {
        let size = OverlayLayout.panelSize(rows: model.rowCount)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        // La marge d'ombre déborde de la carte : on la compense pour que la carte soit à 14 pt du bord.
        let x = area.maxX - size.width + OverlayLayout.shadowMargin - OverlayLayout.trailingInset
        let y = area.maxY - size.height + OverlayLayout.shadowMargin - OverlayLayout.topInset
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func makePanel() -> NSPanel {
        let panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: OverlayLayout.panelSize(rows: 0)),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // l'ombre est dessinée par la vue, aux bords arrondis
        panel.hidesOnDeactivate = false
        panel.onKey = { [weak self] event in MainActor.assumeIsolated { self?.handleKey(event) ?? false } }
        panel.contentView = NSHostingView(rootView: OverlayRootView(model: model) { [weak self] index in
            self?.model.cursor.select(index)
            self?.resolve(index)
        })
        // Un clic ailleurs ferme le panneau. On ignore la notification si le panneau est déjà fermé
        // ou s'il vient de redevenir la fenêtre clé (nouvelle question affichée dans la foulée).
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, !self.panel.isKeyWindow else { return }
                self.hide()
            }
        }
        return panel
    }
}
