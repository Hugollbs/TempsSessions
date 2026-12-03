import Foundation

public enum PeriodKind: String, CaseIterable, Identifiable {
    case day, week, month, last7, last30, all, custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .day: return "Jour"
        case .week: return "Semaine"
        case .month: return "Mois"
        case .last7: return "7 jours"
        case .last30: return "30 jours"
        case .all: return "Tout"
        case .custom: return "Perso."
        }
    }

    /// Jour, semaine et mois se parcourent avec les flèches ← →.
    public var isNavigable: Bool { self == .day || self == .week || self == .month }
}

/// Une période choisie dans le tableau de bord, et comment la transformer en dates.
public struct StatsPeriod: Equatable {
    public var kind: PeriodKind
    /// 0 = la période en cours, -1 = la précédente… Jamais positif.
    public var offset: Int
    /// Bornes de la période « Perso. » (jours entiers, fin incluse).
    public var customStart: Date
    public var customEnd: Date

    public init(kind: PeriodKind = .week, offset: Int = 0, customStart: Date = Date(), customEnd: Date = Date()) {
        self.kind = kind
        self.offset = min(0, offset)
        self.customStart = customStart
        self.customEnd = customEnd
    }

    /// Avance (+1) ou recule (-1) d'une période. Sans effet hors jour/semaine/mois ; on ne va pas dans le futur.
    public func shifted(by steps: Int) -> StatsPeriod {
        guard kind.isNavigable else { return self }
        var copy = self
        copy.offset = min(0, offset + steps)
        return copy
    }

    public func interval(now: Date, calendar: Calendar = .current, firstSession: Date? = nil) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)

        switch kind {
        case .day:
            let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            return DateInterval(start: start, end: end)
        case .week:
            let reference = calendar.date(byAdding: .weekOfYear, value: offset, to: now) ?? now
            return calendar.dateInterval(of: .weekOfYear, for: reference) ?? DateInterval(start: today, end: tomorrow)
        case .month:
            let reference = calendar.date(byAdding: .month, value: offset, to: now) ?? now
            return calendar.dateInterval(of: .month, for: reference) ?? DateInterval(start: today, end: tomorrow)
        case .last7:
            return rolling(days: 7, endingAt: tomorrow, calendar: calendar)
        case .last30:
            return rolling(days: 30, endingAt: tomorrow, calendar: calendar)
        case .all:
            let first = calendar.startOfDay(for: min(firstSession ?? now, now))
            return DateInterval(start: first, end: tomorrow)
        case .custom:
            let first = calendar.startOfDay(for: min(customStart, customEnd))
            let last = calendar.startOfDay(for: max(customStart, customEnd))
            let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last.addingTimeInterval(86_400)
            return DateInterval(start: first, end: end)
        }
    }

    /// La période à laquelle comparer. Si la période est en cours (ex. la semaine n'est pas finie),
    /// on compare sur la MÊME durée écoulée, sinon « +40 % » ne voudrait rien dire.
    public func comparisonInterval(now: Date, calendar: Calendar = .current, firstSession: Date? = nil) -> DateInterval? {
        guard kind != .all else { return nil }
        let current = interval(now: now, calendar: calendar, firstSession: firstSession)

        let previous: DateInterval
        if kind.isNavigable {
            var earlier = self
            earlier.offset -= 1 // volontairement sans le plafond de `shifted`
            previous = earlier.interval(now: now, calendar: calendar, firstSession: firstSession)
        } else {
            // Fenêtres en jours entiers : on recule du même NOMBRE DE JOURS, pas de secondes,
            // sinon un jour de 23 h ou 25 h décale la période précédente d'une heure.
            let days = calendar.dateComponents([.day], from: current.start, to: current.end).day ?? 0
            let start = calendar.date(byAdding: .day, value: -days, to: current.start)
                ?? current.start.addingTimeInterval(-current.duration)
            previous = DateInterval(start: start, end: current.start)
        }

        guard current.contains(now) else { return previous }
        let end = min(previous.end, sameClockTime(as: now, since: current.start, from: previous.start, calendar: calendar))
        return DateInterval(start: previous.start, end: max(previous.start, end))
    }

    /// « Lundi 10 h » → « dimanche 10 h » : on reporte le nombre de JOURS écoulés, puis l'heure d'horloge.
    /// (`date(byAdding: .hour)` ajouterait des heures réelles et donnerait 11 h un jour de 23 h.)
    private func sameClockTime(as now: Date, since currentStart: Date, from previousStart: Date, calendar: Calendar) -> Date {
        let fallback = previousStart.addingTimeInterval(now.timeIntervalSince(currentStart))
        let days = calendar.dateComponents([.day], from: currentStart, to: now).day ?? 0
        let clock = calendar.dateComponents([.hour, .minute, .second], from: now)
        guard let day = calendar.date(byAdding: .day, value: days, to: previousStart),
              let hour = clock.hour, let minute = clock.minute, let second = clock.second,
              let result = calendar.date(bySettingHour: hour, minute: minute, second: second, of: day)
        else { return fallback }
        return result
    }

    /// Titre court : « Aujourd'hui », « Semaine dernière », « Décembre 2026 »…
    public func title(now: Date, calendar: Calendar = .current, firstSession: Date? = nil) -> String {
        let range = interval(now: now, calendar: calendar, firstSession: firstSession)
        switch kind {
        case .day:
            if offset == 0 { return "Aujourd'hui" }
            if offset == -1 { return "Hier" }
            return Self.capitalized(Self.format(range.start, "EEEE d MMMM", calendar))
        case .week:
            if offset == 0 { return "Cette semaine" }
            if offset == -1 { return "Semaine dernière" }
            return "Semaine du \(Self.format(range.start, "d MMM", calendar))"
        case .month:
            if offset == 0 { return "Ce mois-ci" }
            return Self.capitalized(Self.format(range.start, "LLLL yyyy", calendar))
        case .last7: return "7 derniers jours"
        case .last30: return "30 derniers jours"
        case .all: return "Depuis le début"
        case .custom: return "Période personnalisée"
        }
    }

    /// Les dates exactes, en petit sous le titre : « 30 nov. – 6 déc. 2026 ».
    public func rangeText(now: Date, calendar: Calendar = .current, firstSession: Date? = nil) -> String {
        let range = interval(now: now, calendar: calendar, firstSession: firstSession)
        let lastDay = calendar.date(byAdding: .second, value: -1, to: range.end) ?? range.end
        if calendar.isDate(range.start, inSameDayAs: lastDay) {
            return Self.format(range.start, "d MMMM yyyy", calendar)
        }
        let sameYear = calendar.component(.year, from: range.start) == calendar.component(.year, from: lastDay)
        let from = Self.format(range.start, sameYear ? "d MMM" : "d MMM yyyy", calendar)
        return "\(from) – \(Self.format(lastDay, "d MMM yyyy", calendar))"
    }

    // MARK: - Privé

    private func rolling(days: Int, endingAt end: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end.addingTimeInterval(Double(-days) * 86_400)
        return DateInterval(start: start, end: end)
    }

    public static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR") // l'interface de l'app est en français
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    public static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
