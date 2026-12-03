import Foundation

/// Taille des barres du graphique d'évolution : on regroupe quand la période est longue.
public enum BucketSize: Equatable {
    case day, week, month

    public var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}

/// Temps passé par catégorie dans un jour, une semaine ou un mois.
public struct BucketTotal: Equatable, Identifiable {
    public let start: Date
    public var byCategory: [SessionCategory: TimeInterval] = [:]

    public var id: Date { start }
    public var total: TimeInterval { byCategory.values.reduce(0, +) }
}

public struct CategoryShare: Equatable, Identifiable {
    public let category: SessionCategory
    public let duration: TimeInterval
    /// Part du total, entre 0 et 1.
    public let share: Double

    public var id: SessionCategory { category }
}

public enum DayPart: String, CaseIterable {
    case night, morning, afternoon, evening

    public static func of(hour: Int) -> DayPart {
        switch hour {
        case 5..<12: return .morning
        case 12..<18: return .afternoon
        case 18..<24: return .evening
        default: return .night
        }
    }

    public var displayName: String {
        switch self {
        case .night: return "la nuit"
        case .morning: return "le matin"
        case .afternoon: return "l'après-midi"
        case .evening: return "le soir"
        }
    }
}

public struct HeatSlot: Equatable {
    /// 0 = premier jour de la semaine du calendrier (forcée au lundi par l'app).
    public let weekdayIndex: Int
    public let hour: Int
    public let duration: TimeInterval
}

public struct LongestSession: Equatable {
    public let session: Session
    /// Durée comptée dans la période (une session qui déborde est coupée).
    public let duration: TimeInterval
}

public struct Streaks: Equatable {
    /// Jours d'affilée jusqu'à aujourd'hui (ou hier : la série n'est pas perdue avant la fin de la journée).
    public let current: Int
    public let best: Int
}

/// Tout ce que le tableau de bord affiche pour une période.
public struct StatsReport: Equatable {
    public let interval: DateInterval
    public let total: TimeInterval
    public let sessionCount: Int
    /// Catégories non nulles, de la plus longue à la plus courte.
    public let shares: [CategoryShare]
    public let bucketSize: BucketSize
    public let buckets: [BucketTotal]
    /// `heatmap[jour de semaine][heure]` en secondes.
    public let heatmap: [[TimeInterval]]
    public let dayParts: [SessionCategory: [DayPart: TimeInterval]]
    public let longest: LongestSession?
    /// Jours où au moins `minimumActiveDay` secondes ont été enregistrées.
    public let activeDays: Int
    /// Jours écoulés dans la période (ceux qui sont encore à venir ne comptent pas).
    public let elapsedDays: Int
    public let streaks: Streaks

    // MARK: - Valeurs dérivées

    public var averageSession: TimeInterval { sessionCount == 0 ? 0 : total / Double(sessionCount) }
    public var averagePerActiveDay: TimeInterval { activeDays == 0 ? 0 : total / Double(activeDays) }
    public var topCategory: CategoryShare? { shares.first }

    /// La barre la plus haute du graphique d'évolution.
    public var bestBucket: BucketTotal? {
        buckets.filter { $0.total > 0 }.max { $0.total < $1.total }
    }

    /// Le créneau (jour de semaine + heure) où tu passes le plus de temps.
    public var peakSlot: HeatSlot? {
        var best: HeatSlot?
        for (weekday, hours) in heatmap.enumerated() {
            for (hour, duration) in hours.enumerated() where duration > (best?.duration ?? 0) {
                best = HeatSlot(weekdayIndex: weekday, hour: hour, duration: duration)
            }
        }
        return best
    }

    /// Le moment de la journée où cette catégorie est la plus pratiquée.
    public func dominantDayPart(for category: SessionCategory) -> DayPart? {
        dayParts[category]?.max { $0.value < $1.value }?.key
    }

    // MARK: - Construction

    /// - Parameters:
    ///   - sessions: tout l'historique (les séries de jours se calculent sur tout, pas seulement la période).
    ///   - minimumActiveDay: en dessous, une journée n'est pas comptée comme active (évite qu'un essai de 2 s compte).
    public static func make(sessions: [Session], interval: DateInterval, now: Date,
                            calendar: Calendar = .current, minimumActiveDay: TimeInterval = 60) -> StatsReport {
        let limit = min(interval.end, now)
        let size = bucketSize(for: interval)
        var buckets = makeBuckets(interval: interval, size: size, calendar: calendar)
        var bucketIndex: [Date: Int] = [:]
        for (index, bucket) in buckets.enumerated() { bucketIndex[bucket.start] = index }

        var total: TimeInterval = 0
        var count = 0
        var perCategory: [SessionCategory: TimeInterval] = [:]
        var heat = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
        var parts: [SessionCategory: [DayPart: TimeInterval]] = [:]
        var dayTotals: [Date: TimeInterval] = [:]
        var longest: LongestSession?

        for session in sessions {
            // On ne compte que la partie de la session qui tombe dans la période et avant maintenant.
            let start = max(session.start, interval.start)
            let end = min(session.end ?? now, limit)
            guard end > start else { continue }
            let duration = end.timeIntervalSince(start)

            total += duration
            count += 1
            perCategory[session.category, default: 0] += duration
            if duration > (longest?.duration ?? 0) {
                longest = LongestSession(session: session, duration: duration)
            }

            forEachChunk(from: start, to: end, unit: size.component, calendar: calendar) { unitStart, seconds in
                if let index = bucketIndex[unitStart] { buckets[index].byCategory[session.category, default: 0] += seconds }
            }
            forEachChunk(from: start, to: end, unit: .hour, calendar: calendar) { hourStart, seconds in
                let hour = calendar.component(.hour, from: hourStart)
                heat[weekdayIndex(of: hourStart, calendar: calendar)][hour] += seconds
                parts[session.category, default: [:]][DayPart.of(hour: hour), default: 0] += seconds
            }
            forEachChunk(from: start, to: end, unit: .day, calendar: calendar) { dayStart, seconds in
                dayTotals[dayStart, default: 0] += seconds
            }
        }

        let shares = perCategory
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
            .map { CategoryShare(category: $0.key, duration: $0.value, share: total > 0 ? $0.value / total : 0) }

        return StatsReport(
            interval: interval, total: total, sessionCount: count, shares: shares,
            bucketSize: size, buckets: buckets, heatmap: heat, dayParts: parts, longest: longest,
            activeDays: dayTotals.values.filter { $0 >= minimumActiveDay }.count,
            elapsedDays: elapsedDays(from: interval.start, to: limit, calendar: calendar),
            streaks: streaks(sessions: sessions, now: now, calendar: calendar, minimumActiveDay: minimumActiveDay))
    }

    /// Séries de jours actifs sur tout l'historique.
    public static func streaks(sessions: [Session], now: Date, calendar: Calendar = .current,
                               minimumActiveDay: TimeInterval = 60) -> Streaks {
        var dayTotals: [Date: TimeInterval] = [:]
        for session in sessions {
            let end = min(session.end ?? now, now)
            guard end > session.start else { continue }
            forEachChunk(from: session.start, to: end, unit: .day, calendar: calendar) { dayStart, seconds in
                dayTotals[dayStart, default: 0] += seconds
            }
        }
        let activeDays = Set(dayTotals.filter { $0.value >= minimumActiveDay }.keys)
        let sorted = activeDays.sorted()

        var best = 0
        var run = 0
        var previous: Date?
        for day in sorted {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day { run += 1 } else { run = 1 }
            best = max(best, run)
            previous = day
        }

        // La série en cours survit tant qu'hier était actif : la journée d'aujourd'hui n'est pas finie.
        let today = calendar.startOfDay(for: now)
        var day = activeDays.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        var current = 0
        while activeDays.contains(day) {
            current += 1
            guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = before
        }
        return Streaks(current: current, best: best)
    }

    /// Évolution en pourcentage (+0,18 = +18 %). `nil` si la période de comparaison est vide.
    public static func percentChange(from previous: TimeInterval, to current: TimeInterval) -> Double? {
        guard previous > 0 else { return nil }
        return (current - previous) / previous
    }

    // MARK: - Privé

    private static func bucketSize(for interval: DateInterval) -> BucketSize {
        let days = interval.duration / 86_400
        if days <= 45 { return .day }
        if days <= 200 { return .week }
        return .month
    }

    private static func makeBuckets(interval: DateInterval, size: BucketSize, calendar: Calendar) -> [BucketTotal] {
        var result: [BucketTotal] = []
        var cursor = interval.start
        while cursor < interval.end, let unit = calendar.dateInterval(of: size.component, for: cursor) {
            result.append(BucketTotal(start: unit.start))
            cursor = unit.end
            if result.count > 5_000 { break } // garde-fou contre un calendrier qui ne ferait pas avancer le curseur
        }
        return result
    }

    private static func weekdayIndex(of date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
    }

    private static func elapsedDays(from start: Date, to limit: Date, calendar: Calendar) -> Int {
        guard limit > start else { return 0 }
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: limit.addingTimeInterval(-1))
        return (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
    }

    /// Découpe [start, end) selon les unités du calendrier (heures, jours…) et appelle `body`
    /// avec le début de l'unité et le nombre de secondes de la session dedans.
    private static func forEachChunk(from start: Date, to end: Date, unit: Calendar.Component, calendar: Calendar,
                                     _ body: (_ unitStart: Date, _ seconds: TimeInterval) -> Void) {
        var cursor = start
        while cursor < end {
            guard let unitInterval = calendar.dateInterval(of: unit, for: cursor) else { return }
            let chunkEnd = min(end, unitInterval.end)
            body(unitInterval.start, chunkEnd.timeIntervalSince(cursor))
            cursor = chunkEnd > cursor ? chunkEnd : end // on avance toujours
        }
    }
}
