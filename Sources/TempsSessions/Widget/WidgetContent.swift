import SwiftUI
import TempsSessionsCore

extension Color {
    /// Couleur depuis un entier 0xRRGGBB.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Ce que le widget affiche. Indépendant de la fenêtre : on peut le rendre en image pour le tester.
struct WidgetContent: Equatable {
    var title: String
    var subtitle: String?
    var tint: Color
    /// Pastille pleine pour une session en cours, anneau vide quand rien ne tourne.
    var isActive: Bool

    /// Texte lu par VoiceOver : le widget est visuel et disparaît vite.
    var announcement: String { [title, subtitle].compactMap { $0 }.joined(separator: ", ") }

    private static let idleTint = Color.white.opacity(0.55)

    /// `runningElapsed` : durée de la session en cours selon le tracker (horloge monotone).
    static func make(for change: TrackerChange, now: Date, runningElapsed: TimeInterval? = nil) -> WidgetContent {
        switch change {
        case let .started(session, previous):
            let subtitle = previous.map {
                "après \($0.category.displayName) · \(DurationFormat.short($0.duration(at: now)))"
            } ?? "Session lancée"
            return WidgetContent(title: session.category.displayName, subtitle: subtitle,
                                 tint: Color(hex: session.category.colorHex), isActive: true)
        case let .stopped(session):
            return WidgetContent(
                title: "Arrêté",
                subtitle: "\(session.category.displayName) · \(DurationFormat.short(session.duration(at: now)))",
                tint: idleTint, isActive: false)
        case let .alreadyRunning(session):
            return WidgetContent(
                title: session.category.displayName,
                subtitle: "Déjà en cours · \(DurationFormat.short(runningElapsed ?? session.duration(at: now)))",
                tint: Color(hex: session.category.colorHex), isActive: true)
        case .nothingToStop:
            return WidgetContent(title: "Rien en cours", subtitle: nil, tint: idleTint, isActive: false)
        }
    }
}
