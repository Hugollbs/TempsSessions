import Foundation

/// Où en est-on dans le cycle pomodoro : 50 min de travail, puis 10 min de pause conseillée.
public enum PomodoroPhase: Equatable {
    case work(remaining: TimeInterval)
    case rest(remaining: TimeInterval)
}

/// Identifie une pause conseillée (quelle série, quel cycle) : sert à ne l'annoncer qu'une fois.
public struct BreakID: Hashable {
    public let streakStart: Date
    public let cycleIndex: Int
}

public struct PomodoroState: Equatable {
    public let streakStart: Date
    public let cycleIndex: Int
    /// Durée de la série de travail en cours, pauses comprises.
    public let elapsed: TimeInterval
    public let phase: PomodoroPhase

    /// Non nil seulement pendant une pause conseillée.
    public var breakID: BreakID? {
        if case .rest = phase { return BreakID(streakStart: streakStart, cycleIndex: cycleIndex) }
        return nil
    }
}

/// Le pomodoro ne fait que RECOMMANDER : la pause reste du temps de travail pour les statistiques,
/// la session continue de tourner. Il ne sait pas si Hugo fait vraiment la pause.
public enum Pomodoro {
    public static let workDuration: TimeInterval = 50 * 60
    public static let restDuration: TimeInterval = 10 * 60
    /// Catégories qui comptent comme du travail (les étapes de Project sont enregistrées en N7).
    public static let workCategories: Set<SessionCategory> = [.n7, .project]

    private static var cycleDuration: TimeInterval { workDuration + restDuration }

    /// Série de travail cumulée : la session en cours, plus les sessions de travail qui la précèdent
    /// tant qu'il y a moins de `restDuration` entre deux. Changer d'étape (⌃⌥T) ferme une session et
    /// en ouvre une autre : sans ce cumul, le cycle repartirait à zéro à chaque changement.
    /// 10 min ou plus sans travail = vraie pause = nouvelle série.
    /// `runningElapsed` vient du tracker (horloge monotone), comme l'affichage de la durée.
    public static func state(sessions: [Session], runningElapsed: TimeInterval?) -> PomodoroState? {
        guard let running = sessions.last(where: { $0.isRunning }),
              workCategories.contains(running.category),
              let runningElapsed else { return nil }

        let earlier = sessions
            .filter { $0.id != running.id && $0.start < running.start && workCategories.contains($0.category) }
            .sorted { $0.start > $1.start }

        var streakStart = running.start
        for session in earlier {
            guard let end = session.end else { continue }
            if streakStart.timeIntervalSince(end) >= restDuration { break }
            streakStart = min(streakStart, session.start)
        }

        let elapsed = max(0, running.start.timeIntervalSince(streakStart) + runningElapsed)
        let cycleIndex = Int(elapsed / cycleDuration)
        let position = elapsed - Double(cycleIndex) * cycleDuration
        let phase: PomodoroPhase = position < workDuration
            ? .work(remaining: workDuration - position)
            : .rest(remaining: cycleDuration - position)
        return PomodoroState(streakStart: streakStart, cycleIndex: cycleIndex, elapsed: elapsed, phase: phase)
    }

    /// Texte ajouté à la durée dans la barre de menus.
    public static func label(for state: PomodoroState) -> String {
        switch state.phase {
        case let .work(remaining): return "pause dans \(minutes(remaining)) min"
        case let .rest(remaining): return "⏸ pause, encore \(minutes(remaining)) min"
        }
    }

    /// Arrondi au-dessus : à 30 s de la pause on affiche « 1 min », jamais « 0 min ».
    private static func minutes(_ seconds: TimeInterval) -> Int {
        max(1, Int((seconds / 60).rounded(.up)))
    }
}
