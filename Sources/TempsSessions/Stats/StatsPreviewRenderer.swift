import AppKit
import SwiftUI
import TempsSessionsCore

/// Générateur pseudo-aléatoire à graine fixe : le jeu d'exemple est toujours identique.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 { // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Historique fictif (jamais utilisé en vrai) pour juger le tableau de bord sans toucher aux données de l'utilisateur.
enum SampleData {
    static func sessions(endingAt now: Date, calendar: Calendar, days: Int = 70) -> [Session] {
        var random = SeededGenerator(seed: 42)
        var result: [Session] = []
        let today = calendar.startOfDay(for: now)

        func chance(_ probability: Double) -> Bool { Double.random(in: 0..<1, using: &random) < probability }
        func minutes(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }

        for offset in stride(from: days, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day) // 1 = dimanche
            let isWeekend = weekday == 1 || weekday == 7
            let isTuesdayOrThursday = weekday == 3 || weekday == 5
            if chance(0.08) { continue } // un jour sans rien de temps en temps

            var slots: [(SessionCategory, hour: Double, length: ClosedRange<Int>)] = []
            if !isWeekend {
                if chance(0.85) { slots.append((.n7, 9, 60...150)) }
                if chance(0.6) { slots.append((.ae, 14, 45...120)) }
                if chance(0.7) { slots.append((.divertissement, 22, 30...100)) }
            } else if chance(0.9) {
                slots.append((.divertissement, 15, 60...180))
            }
            if chance(0.5) { slots.append((.echecs, 12.5, 20...40)) }
            if chance(0.7) { slots.append((.echecs, 21, 20...60)) }
            if isTuesdayOrThursday, chance(0.8) { slots.append((.ae, 18, 60...120)) }

            for slot in slots {
                let jitter = Double(minutes(-20...20)) / 60
                let start = day.addingTimeInterval((slot.hour + jitter) * 3_600)
                let end = start.addingTimeInterval(Double(minutes(slot.length)) * 60)
                if end < now.addingTimeInterval(-60) { // jamais dans le futur
                    result.append(Session(category: slot.0, start: start, end: end))
                }
            }
        }
        return result
    }
}

/// `TempsSessions --render-stats dossier` : dessine le tableau de bord dans des images PNG.
@MainActor
enum StatsPreviewRenderer {
    static func render(to directory: URL) throws {
        let calendar = StatsViewModel.mondayCalendar()
        let now = Date()
        let sample = SampleData.sessions(endingAt: now, calendar: calendar)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let cases: [(String, StatsPeriod, [Session], ColorScheme)] = [
            ("stats-30j-clair", StatsPeriod(kind: .last30), sample, .light),
            ("stats-30j-sombre", StatsPeriod(kind: .last30), sample, .dark),
            ("stats-semaine-sombre", StatsPeriod(kind: .week), sample, .dark),
            ("stats-vide-clair", StatsPeriod(kind: .day), [], .light),
            // Plus de 200 jours : barres par mois, la dernière (mois en cours) doit être visible.
            ("stats-tout-mois-clair", StatsPeriod(kind: .all),
             SampleData.sessions(endingAt: now, calendar: calendar, days: 260), .light),
        ]
        for (name, period, sessions, scheme) in cases {
            let model = StatsViewModel(sessionsProvider: { sessions }, nowProvider: { now },
                                       calendar: calendar, period: period)
            let png = try pngData(of: StatsView(model: model), dark: scheme == .dark)
            try png.write(to: directory.appendingPathComponent("\(name).png"))
        }
    }

    /// `ImageRenderer` ne dessine pas ScrollView/Charts : on fait vivre la vue dans une fenêtre
    /// jamais affichée, puis on copie son contenu (aucune permission de capture d'écran nécessaire).
    private static func pngData(of view: StatsView, dark: Bool) throws -> Data {
        let size = NSSize(width: 940, height: 1000)
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        // Laisse SwiftUI/Charts terminer leur mise en page asynchrone avant la copie.
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        hosting.layoutSubtreeIfNeeded()

        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
