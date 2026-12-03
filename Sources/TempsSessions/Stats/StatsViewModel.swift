import SwiftUI
import TempsSessionsCore

/// État du tableau de bord : la période choisie et les rapports calculés pour elle.
@MainActor
final class StatsViewModel: ObservableObject {
    @Published var period: StatsPeriod {
        didSet { recompute() }
    }
    @Published private(set) var report: StatsReport
    /// Rapport de la période de comparaison (`nil` pour « Tout »).
    @Published private(set) var comparison: StatsReport?
    @Published private(set) var now: Date

    let calendar: Calendar
    private let sessionsProvider: () -> [Session]
    private let nowProvider: () -> Date
    private(set) var firstSession: Date?

    /// Interface en français : la semaine commence le lundi quelle que soit la région du Mac
    /// (sinon « Cette semaine » changerait de sens sur un Mac réglé en région US).
    nonisolated static func mondayCalendar() -> Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    init(sessionsProvider: @escaping () -> [Session], nowProvider: @escaping () -> Date = Date.init,
         calendar: Calendar = StatsViewModel.mondayCalendar(), period: StatsPeriod = StatsPeriod(kind: .week)) {
        self.sessionsProvider = sessionsProvider
        self.nowProvider = nowProvider
        self.calendar = calendar
        self.period = period

        let now = nowProvider()
        let sessions = sessionsProvider()
        let built = Self.build(period: period, sessions: sessions, now: now, calendar: calendar)
        self.now = now
        self.firstSession = built.first
        self.report = built.report
        self.comparison = built.comparison
    }

    /// À rappeler quand les sessions changent ou que le temps passe (la session en cours grandit).
    func refresh() { recompute() }

    func select(kind: PeriodKind) {
        var updated = period
        updated.kind = kind
        updated.offset = 0
        period = updated
    }

    func step(_ steps: Int) { period = period.shifted(by: steps) }

    // MARK: - Affichage

    /// Dates permises en période personnalisée : de la première session à aujourd'hui
    /// (une faute de frappe sur l'année donnait des milliers de barres vides).
    var customDateRange: ClosedRange<Date> {
        calendar.startOfDay(for: min(firstSession ?? now, now))...now
    }

    var title: String { period.title(now: now, calendar: calendar, firstSession: firstSession) }
    var rangeText: String { period.rangeText(now: now, calendar: calendar, firstSession: firstSession) }

    var canGoForward: Bool { period.kind.isNavigable && period.offset < 0 }

    /// On ne remonte pas avant le premier jour enregistré : pas de pages vides à l'infini.
    var canGoBack: Bool {
        guard period.kind.isNavigable, let firstSession else { return false }
        let previous = period.shifted(by: -1).interval(now: now, calendar: calendar, firstSession: firstSession)
        return previous.end > calendar.startOfDay(for: firstSession)
    }

    var totalChange: Double? {
        comparison.flatMap { StatsReport.percentChange(from: $0.total, to: report.total) }
    }

    var countChange: Double? {
        comparison.flatMap {
            StatsReport.percentChange(from: Double($0.sessionCount), to: Double(report.sessionCount))
        }
    }

    // MARK: - Privé

    private func recompute() {
        let now = nowProvider()
        let built = Self.build(period: period, sessions: sessionsProvider(), now: now, calendar: calendar)
        self.now = now
        firstSession = built.first
        report = built.report
        comparison = built.comparison
    }

    private static func build(period: StatsPeriod, sessions: [Session], now: Date, calendar: Calendar)
        -> (first: Date?, report: StatsReport, comparison: StatsReport?)
    {
        let first = sessions.map(\.start).min()
        let interval = period.interval(now: now, calendar: calendar, firstSession: first)
        let report = StatsReport.make(sessions: sessions, interval: interval, now: now, calendar: calendar)
        let comparison = period.comparisonInterval(now: now, calendar: calendar, firstSession: first).map {
            StatsReport.make(sessions: sessions, interval: $0, now: now, calendar: calendar)
        }
        return (first, report, comparison)
    }
}
