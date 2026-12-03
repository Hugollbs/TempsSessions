import Charts
import SwiftUI
import TempsSessionsCore

/// Calendrier en français pour les noms de jours (l'interface de l'app est en français).
private func frenchCalendar(from calendar: Calendar) -> Calendar {
    var copy = calendar
    copy.locale = Locale(identifier: "fr_FR")
    return copy
}

// MARK: - Évolution

/// Barres empilées par catégorie. Survole une barre pour voir son détail.
struct EvolutionCard: View {
    let report: StatsReport
    let calendar: Calendar
    @State private var hovered: BucketTotal?

    private var unit: Calendar.Component { report.bucketSize.component }

    var body: some View {
        Card(title: "Évolution", trailing: hoverSummary) {
            chart
                .frame(height: 230)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(report.buckets) { bucket in
                ForEach(SessionCategory.allCases) { category in
                    if let seconds = bucket.byCategory[category], seconds > 0 {
                        BarMark(x: .value("Date", bucket.start, unit: unit, calendar: calendar),
                                y: .value("Heures", seconds / 3600))
                            .foregroundStyle(by: .value("Catégorie", category.displayName))
                    }
                }
            }
            if let hovered {
                RuleMark(x: .value("Date", hovered.start, unit: unit, calendar: calendar))
                    .foregroundStyle(Color.primary.opacity(0.10))
            }
        }
        // Sans ceci, l'axe ne montrerait que les jours qui ont des barres.
        .chartXScale(domain: domain)
        .chartForegroundStyleScale(domain: SessionCategory.allCases.map(\.displayName),
                                   range: SessionCategory.allCases.map(\.color))
        .chartLegend(.hidden) // la liste « Répartition » fait déjà légende
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let hours = value.as(Double.self) { Text(Self.hoursLabel(hours)) }
                }
            }
        }
        .chartXAxis {
            // `calendar:` explicite partout : sinon Swift Charts prend le calendrier du Mac (dimanche en
            // région US) et les barres « semaine » seraient décalées d'un jour par rapport au rapport.
            AxisMarks(values: .stride(by: unit, count: strideCount, calendar: calendar)) { _ in
                AxisValueLabel(format: xAxisFormat, centered: true)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            let origin = geometry[proxy.plotAreaFrame].origin
                            if let date: Date = proxy.value(atX: location.x - origin.x) {
                                hovered = report.buckets.last { $0.start <= date }
                            }
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
        .accessibilityLabel("Évolution du temps passé")
        .accessibilityValue("Total \(DurationFormat.short(report.total)) sur \(report.buckets.count) \(bucketWord)")
    }

    // MARK: - Axes

    /// Jusqu'à la fin de l'unité de la DERNIÈRE barre : une barre « mois » ou « semaine » est centrée sur
    /// son unité entière ; couper l'axe au jour courant la rendait invisible ou tronquée.
    private var domain: ClosedRange<Date> {
        let start = report.buckets.first?.start ?? report.interval.start
        let lastUnitEnd = report.buckets.last.flatMap { calendar.dateInterval(of: unit, for: $0.start)?.end }
        return start...max(start, report.interval.end, lastUnitEnd ?? start)
    }

    private var strideCount: Int {
        let count = report.buckets.count
        let usual: Int
        switch report.bucketSize {
        case .day: usual = count <= 7 ? 1 : (count <= 14 ? 2 : 5)
        case .week: usual = count <= 14 ? 1 : 4
        case .month: usual = count <= 12 ? 1 : 3
        }
        // Au plus ~12 libellés, même sur une très longue période personnalisée.
        return max(usual, (count + 11) / 12)
    }

    private var xAxisFormat: Date.FormatStyle {
        let base = Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: calendar, timeZone: calendar.timeZone)
        switch report.bucketSize {
        case .day: return report.buckets.count <= 7 ? base.weekday(.abbreviated) : base.day().month(.abbreviated)
        case .week: return base.day().month(.abbreviated)
        case .month: return base.month(.abbreviated)
        }
    }

    private var bucketWord: String {
        switch report.bucketSize {
        case .day: return "jours"
        case .week: return "semaines"
        case .month: return "mois"
        }
    }

    private static func hoursLabel(_ hours: Double) -> String {
        if hours == 0 { return "0" }
        if hours < 1 { return "\(Int((hours * 60).rounded())) min" }
        if hours == hours.rounded() { return "\(Int(hours)) h" }
        return String(format: "%.1f h", hours)
    }

    // MARK: - Survol

    private var hoverSummary: String? {
        guard let hovered else { return nil }
        let pattern: String
        switch report.bucketSize {
        case .day: pattern = "EEE d MMM"
        case .week: pattern = "'sem. du' d MMM"
        case .month: pattern = "LLLL yyyy"
        }
        let label = StatsPeriod.format(hovered.start, pattern, calendar)
        guard hovered.total > 0 else { return "\(label) · rien" }
        let detail = SessionCategory.allCases.compactMap { category in
            hovered.byCategory[category].map { "\(category.displayName) \(DurationFormat.short($0))" }
        }
        return "\(label) · \(DurationFormat.short(hovered.total)) (\(detail.joined(separator: ", ")))"
    }
}

// MARK: - Rythme

/// Grille jour de semaine × heure : plus c'est foncé, plus tu y passes de temps.
struct HeatmapCard: View {
    let report: StatsReport
    let calendar: Calendar

    private var maxValue: TimeInterval { report.heatmap.flatMap { $0 }.max() ?? 0 }
    private let accent = Color(hex: 0x0A84FF)

    var body: some View {
        Card(title: "Rythme hebdomadaire") {
            VStack(alignment: .leading, spacing: 10) {
                grid
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Rythme hebdomadaire")
                    .accessibilityValue(peakDescription)
                legend
            }
        }
    }

    private var grid: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<7, id: \.self) { day in
                GridRow {
                    Text(weekdayName(day, short: true))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .leading)
                    ForEach(0..<24, id: \.self) { hour in cell(day: day, hour: hour) }
                }
            }
            GridRow {
                Color.clear.frame(width: 34, height: 1)
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour % 6 == 0 ? "\(hour)" : "")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func cell(day: Int, hour: Int) -> some View {
        let value = report.heatmap[day][hour]
        // La racine carrée évite qu'un seul gros créneau écrase tous les autres en presque-blanc.
        let intensity = maxValue > 0 ? (value / maxValue).squareRoot() : 0
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(value > 0 ? accent.opacity(0.18 + 0.82 * intensity) : Color.primary.opacity(0.05))
            .frame(height: 18)
            .help(value > 0 ? "\(weekdayName(day, short: false)), \(hour) h : \(DurationFormat.short(value))" : "")
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Text("moins").font(.system(size: 10)).foregroundStyle(.tertiary)
            ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { level in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(level == 0 ? Color.primary.opacity(0.05) : accent.opacity(0.18 + 0.82 * level.squareRoot()))
                    .frame(width: 14, height: 8)
            }
            Text("plus").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .accessibilityHidden(true)
    }

    private var peakDescription: String {
        guard let peak = report.peakSlot else { return "aucune donnée" }
        return "pic le \(weekdayName(peak.weekdayIndex, short: false)) à \(peak.hour) h"
    }

    private func weekdayName(_ index: Int, short: Bool) -> String {
        let french = frenchCalendar(from: calendar)
        let symbols = short ? french.shortWeekdaySymbols : french.weekdaySymbols
        return symbols[(calendar.firstWeekday - 1 + index) % 7]
    }
}

// MARK: - À retenir

struct InsightsCard: View {
    let report: StatsReport
    let calendar: Calendar

    private struct Line: Identifiable {
        let symbol: String
        let text: String
        var id: String { symbol + text }
    }

    var body: some View {
        Card(title: "À retenir") {
            VStack(alignment: .leading, spacing: 13) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: line.symbol)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        Text(line.text)
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var lines: [Line] {
        var result: [Line] = []

        if let top = report.topCategory {
            result.append(Line(symbol: "circle.hexagongrid", text: "Catégorie dominante : \(top.category.displayName) (\(Int((top.share * 100).rounded())) %)"))
        }
        if let best = report.bestBucket {
            result.append(Line(symbol: "star", text: "\(bestLabel) : \(bucketName(best)) · \(DurationFormat.short(best.total))"))
        }
        if let peak = report.peakSlot {
            let day = frenchCalendar(from: calendar).weekdaySymbols[(calendar.firstWeekday - 1 + peak.weekdayIndex) % 7]
            result.append(Line(symbol: "clock", text: "Pic d'activité : \(day), \(peak.hour) h–\((peak.hour + 1) % 24) h"))
        }
        if let streak = streakText {
            result.append(Line(symbol: "flame", text: streak))
        }
        if report.elapsedDays > 0 {
            result.append(Line(symbol: "calendar", text: "Jours actifs : \(report.activeDays) sur \(report.elapsedDays)"))
        }
        if report.activeDays > 0 {
            result.append(Line(symbol: "gauge.with.dots.needle.33percent",
                               text: "Moyenne par jour actif : \(DurationFormat.short(report.averagePerActiveDay))"))
        }
        return result
    }

    private var streakText: String? {
        let streaks = report.streaks
        if streaks.current > 0 {
            let days = "\(streaks.current) \(streaks.current > 1 ? "jours" : "jour")"
            return streaks.best > streaks.current ? "Série en cours : \(days) · record \(streaks.best)"
                                                  : "Série en cours : \(days) · ton record"
        }
        return streaks.best > 0 ? "Record de série : \(streaks.best) \(streaks.best > 1 ? "jours" : "jour")" : nil
    }

    private var bestLabel: String {
        switch report.bucketSize {
        case .day: return "Meilleur jour"
        case .week: return "Meilleure semaine"
        case .month: return "Meilleur mois"
        }
    }

    private func bucketName(_ bucket: BucketTotal) -> String {
        switch report.bucketSize {
        case .day: return StatsPeriod.format(bucket.start, "EEEE d MMM", calendar)
        case .week: return "du \(StatsPeriod.format(bucket.start, "d MMM", calendar))"
        case .month: return StatsPeriod.format(bucket.start, "LLLL yyyy", calendar)
        }
    }
}
