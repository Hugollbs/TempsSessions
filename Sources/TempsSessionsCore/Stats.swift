import Foundation

public enum Stats {
    /// Temps par catégorie dans `interval`. Une session à cheval sur la borne
    /// (ex. minuit) n'est comptée que pour la partie qui est dans l'intervalle.
    public static func totals(of sessions: [Session], in interval: DateInterval, now: Date) -> [SessionCategory: TimeInterval] {
        var result: [SessionCategory: TimeInterval] = [:]
        for session in sessions {
            let start = max(session.start, interval.start)
            let end = min(session.end ?? now, interval.end)
            if end > start {
                result[session.category, default: 0] += end.timeIntervalSince(start)
            }
        }
        return result
    }

    public static func today(calendar: Calendar = .current, now: Date) -> DateInterval {
        calendar.dateInterval(of: .day, for: now) ?? DateInterval(start: now, duration: 0)
    }

    /// La semaine suit le calendrier du système (lundi en France).
    public static func thisWeek(calendar: Calendar = .current, now: Date) -> DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: now) ?? DateInterval(start: now, duration: 0)
    }
}

public enum DurationFormat {
    /// "< 1 min", "42 min", "1 h 05".
    public static func short(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if seconds < 60 { return "< 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}
