import AppKit
import TempsSessionsCore

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// L'icône de la barre de menus et son menu : session en cours, démarrage, stats du jour.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let tracker: SessionTracker
    private let dataFolder: URL
    private let warnings: () -> [String]
    private let onStart: (SessionCategory) -> Void
    private let onStop: () -> Void
    private let onShowStats: () -> Void
    private var refreshTimer: Timer?

    /// Le libellé de la barre (durée en minutes) n'a pas besoin d'être plus fréquent.
    private let refreshInterval: TimeInterval = 15

    init(tracker: SessionTracker, dataFolder: URL, warnings: @escaping () -> [String],
         onStart: @escaping (SessionCategory) -> Void, onStop: @escaping () -> Void,
         onShowStats: @escaping () -> Void) {
        self.onShowStats = onShowStats
        self.tracker = tracker
        self.dataFolder = dataFolder
        self.warnings = warnings
        self.onStart = onStart
        self.onStop = onStop
        super.init()

        let menu = NSMenu()
        // Sinon AppKit active tout item qui a une action et ignore `isEnabled` (« Arrêter » sans session).
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.setAccessibilityLabel("Temps Sessions")
        refresh()
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Mode .common : le libellé continue de se mettre à jour même menu ouvert.
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Met à jour l'icône : pastille colorée + nom + durée, ou anneau vide sans session.
    func refresh() {
        guard let button = statusItem.button else { return }
        if let session = tracker.current {
            button.image = Self.dot(color: NSColor(hex: session.category.colorHex), size: 9)
            let elapsed = DurationFormat.short(tracker.currentElapsed() ?? 0)
            button.title = " \(Self.barTitle(for: session)) · \(elapsed)\(pomodoroSuffix())"
        } else {
            button.image = Self.ring()
            button.title = ""
        }
    }

    /// « · pause dans 38 min » pour N7 et Project, rien pour les autres catégories.
    private func pomodoroSuffix() -> String {
        guard let state = Pomodoro.state(sessions: tracker.sessions, runningElapsed: tracker.currentElapsed()) else { return "" }
        return " · \(Pomodoro.label(for: state))"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date()

        if let session = tracker.current {
            menu.addItem(disabled("\(Self.menuTitle(for: session)) · \(DurationFormat.short(tracker.currentElapsed() ?? 0))\(pomodoroSuffix())"))
        } else {
            menu.addItem(disabled("Aucune session en cours"))
        }
        menu.addItem(.separator())

        for category in SessionCategory.allCases {
            let item = NSMenuItem(title: category.displayName, action: #selector(startFromMenu(_:)),
                                  keyEquivalent: category.shortcutLetter.lowercased())
            item.keyEquivalentModifierMask = [.control, .option] // affiche ⌃⌥ + lettre
            item.target = self
            item.representedObject = category.rawValue
            item.image = Self.dot(color: NSColor(hex: category.colorHex), size: 9)
            item.state = tracker.current?.category == category ? .on : .off
            menu.addItem(item)
        }
        let stop = NSMenuItem(title: "Arrêter", action: #selector(stopFromMenu), keyEquivalent: stopShortcutLetter.lowercased())
        stop.keyEquivalentModifierMask = [.control, .option]
        stop.target = self
        stop.isEnabled = tracker.current != nil
        menu.addItem(stop)

        menu.addItem(.separator())
        addStats(title: "Aujourd'hui", interval: Stats.today(now: now), now: now, to: menu)
        menu.addItem(.separator())
        addStats(title: "Cette semaine", interval: Stats.thisWeek(now: now), now: now, to: menu)
        menu.addItem(.separator())
        if addSteps(now: now, to: menu) { menu.addItem(.separator()) }

        for warning in warnings() {
            menu.addItem(disabled("⚠︎ \(warning)"))
        }
        let stats = NSMenuItem(title: "Statistiques…", action: #selector(showStats), keyEquivalent: "")
        stats.target = self
        stats.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil)
        menu.addItem(stats)
        let folder = NSMenuItem(title: "Ouvrir le dossier des données", action: #selector(openDataFolder), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)
        menu.addItem(NSMenuItem(title: "Quitter Temps Sessions", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// Les dernières étapes de Project travaillées, avec le temps réel passé dessus (toutes sessions confondues).
    /// Renvoie `false` si rien n'a encore été fait sur une étape : pas de section vide.
    private func addSteps(now: Date, to menu: NSMenu) -> Bool {
        var seen = Set<Int>()
        var steps: [TaskRef] = []
        for session in tracker.sessions.reversed() {
            guard let task = session.task, seen.insert(task.stepID).inserted else { continue }
            steps.append(task)
            if steps.count == Self.stepsShown { break }
        }
        guard !steps.isEmpty else { return false }
        let totals = ProjectTime.perStep(tracker.sessions, now: now)
        menu.addItem(header("Étapes de Project"))
        for task in steps {
            let mark: String
            switch ProjectTime.lastOutcome(forStep: task.stepID, in: tracker.sessions) {
            case .done: mark = " ✓"
            case .toResume: mark = " ↻"
            case nil: mark = ""
            }
            menu.addItem(statLine(Self.clipped(task.stepTitle, 26) + mark, DurationFormat.short(totals[task.stepID] ?? 0)))
        }
        return true
    }

    private static let stepsShown = 6

    /// Dans la barre de menus la place est comptée : le titre d'une étape est raccourci.
    private static func barTitle(for session: Session) -> String {
        session.task.map { clipped($0.stepTitle, 22) } ?? session.category.displayName
    }

    private static func menuTitle(for session: Session) -> String {
        session.task.map { "\($0.projectName) · \(clipped($0.stepTitle, 30))" } ?? session.category.displayName
    }

    private static func clipped(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }

    private func addStats(title: String, interval: DateInterval, now: Date, to menu: NSMenu) {
        menu.addItem(header(title))
        let totals = Stats.totals(of: tracker.sessions, in: interval, now: now)
        let lines = SessionCategory.allCases.compactMap { category in totals[category].map { (category, $0) } }
        if lines.isEmpty {
            menu.addItem(disabled("Rien d'enregistré"))
            return
        }
        for (category, time) in lines {
            menu.addItem(statLine(category.displayName, DurationFormat.short(time)))
        }
        if lines.count > 1 {
            menu.addItem(statLine("Total", DurationFormat.short(lines.reduce(0) { $0 + $1.1 })))
        }
    }

    // MARK: - Actions

    @objc private func startFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let category = SessionCategory(rawValue: raw) else { return }
        onStart(category)
    }

    @objc private func stopFromMenu() { onStop() }

    @objc private func showStats() { onShowStats() }

    @objc private func openDataFolder() {
        try? FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dataFolder)
    }

    // MARK: - Éléments de menu

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: title.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
            .kern: 0.6,
        ])
        return item
    }

    /// Nom à gauche, durée alignée à droite grâce à une tabulation.
    private func statLine(_ name: String, _ value: String) -> NSMenuItem {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 190)]
        let item = NSMenuItem()
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: "\(name)\t\(value)", attributes: [
            .font: NSFont.menuFont(ofSize: 0),
            .paragraphStyle: style,
        ])
        return item
    }

    // MARK: - Icônes

    private static func dot(color: NSColor, size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Anneau vide en image « template » : macOS le teinte selon le thème de la barre de menus.
    private static func ring() -> NSImage {
        let image = NSImage(size: NSSize(width: 11, height: 11), flipped: false) { rect in
            NSColor.black.setStroke()
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1.25, dy: 1.25))
            path.lineWidth = 1.5
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
