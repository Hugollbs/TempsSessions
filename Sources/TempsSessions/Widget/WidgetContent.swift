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
    /// Vert système, la couleur de la catégorie Échecs étant déjà prise par le sens « détente ».
    private static let breakTint = Color(hex: 0x30D158)

    /// Recommandation de pause. La session continue : la pause compte comme du travail.
    static func pomodoroBreak(workedFor elapsed: TimeInterval) -> WidgetContent {
        WidgetContent(title: "Pause de 10 min",
                      subtitle: "\(DurationFormat.short(elapsed)) de travail · la session continue",
                      tint: breakTint, isActive: true)
    }

    /// `runningElapsed` : durée de la session en cours selon le tracker (horloge monotone).
    static func make(for change: TrackerChange, now: Date, runningElapsed: TimeInterval? = nil) -> WidgetContent {
        switch change {
        case let .started(session, previous):
            // Une étape de Project affiche son projet : le titre seul ne dit pas de quoi il s'agit.
            let after = previous.map { "après \($0.title) · \(DurationFormat.short($0.duration(at: now)))" }
            let subtitle = [session.task?.projectName, after].compactMap { $0 }.joined(separator: " · ")
            return WidgetContent(title: session.title, subtitle: subtitle.isEmpty ? "Session lancée" : subtitle,
                                 tint: Color(hex: session.category.colorHex), isActive: true)
        case let .stopped(session):
            return WidgetContent(
                title: "Arrêté",
                subtitle: "\(session.title) · \(DurationFormat.short(session.duration(at: now)))",
                tint: idleTint, isActive: false)
        case let .alreadyRunning(session):
            return WidgetContent(
                title: session.title,
                subtitle: "Déjà en cours · \(DurationFormat.short(runningElapsed ?? session.duration(at: now)))",
                tint: Color(hex: session.category.colorHex), isActive: true)
        case .nothingToStop:
            return WidgetContent(title: "Rien en cours", subtitle: nil, tint: idleTint, isActive: false)
        }
    }
}
