import SwiftUI
import TempsSessionsCore

extension SessionCategory {
    var color: Color { Color(hex: colorHex) }
}

/// Le tableau de bord. Les graphiques sont dans `StatsCharts.swift`.
struct StatsView: View {
    @ObservedObject var model: StatsViewModel
    var onClose: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                periodPicker
                if model.report.total > 0 {
                    summaryRow
                    HStack(alignment: .top, spacing: 14) {
                        DistributionCard(report: model.report)
                            .frame(width: 320)
                        EvolutionCard(report: model.report, calendar: model.calendar)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        HeatmapCard(report: model.report, calendar: model.calendar)
                        InsightsCard(report: model.report, calendar: model.calendar)
                            .frame(width: 320)
                    }
                } else {
                    emptyState
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 36) // laisse la place aux boutons de la fenêtre (barre de titre transparente)
            .padding(.bottom, 28)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(windowShortcuts)
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.title)
                    .font(.system(size: 28, weight: .semibold))
                Text(model.rangeText)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                navigationButton("chevron.left", label: "Période précédente", enabled: model.canGoBack) { model.step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                navigationButton("chevron.right", label: "Période suivante", enabled: model.canGoForward) { model.step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }
        }
    }

    private func navigationButton(_ symbol: String, label: String, enabled: Bool,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .help(label)
        .accessibilityLabel(label)
    }

    private var periodPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Période", selection: Binding(get: { model.period.kind }, set: { model.select(kind: $0) })) {
                ForEach(PeriodKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if model.period.kind == .custom {
                HStack(spacing: 10) {
                    Text("Du").foregroundStyle(.secondary)
                    DatePicker("Début", selection: Binding(get: { model.period.customStart },
                                                           set: { value in var p = model.period; p.customStart = value; model.period = p }),
                               in: model.customDateRange, displayedComponents: .date)
                        .labelsHidden()
                    Text("au").foregroundStyle(.secondary)
                    DatePicker("Fin", selection: Binding(get: { model.period.customEnd },
                                                         set: { value in var p = model.period; p.customEnd = value; model.period = p }),
                               in: model.customDateRange, displayedComponents: .date)
                        .labelsHidden()
                }
                .font(.system(size: 13))
            }
        }
    }

    // MARK: - Chiffres clés

    private var summaryRow: some View {
        let report = model.report
        return HStack(spacing: 14) {
            KPI(label: "Temps total", value: DurationFormat.short(report.total), caption: deltaText(model.totalChange))
            KPI(label: "Sessions", value: "\(report.sessionCount)", caption: deltaText(model.countChange))
            KPI(label: "Durée moyenne", value: DurationFormat.short(report.averageSession), caption: "par session")
            KPI(label: "Plus longue",
                value: report.longest.map { DurationFormat.short($0.duration) } ?? "—",
                caption: report.longest?.session.category.displayName ?? " ")
        }
    }

    /// Évolution par rapport à la période de comparaison (voir `StatsPeriod.comparisonInterval`).
    private func deltaText(_ change: Double?) -> String {
        guard model.comparison != nil else { return " " } // « Tout » n'a pas de comparaison
        guard let change else { return "pas de données avant" }
        let arrow = change > 0.005 ? "▲" : (change < -0.005 ? "▼" : "▬")
        return "\(arrow) \(Int((abs(change) * 100).rounded())) % vs période préc."
    }

    // MARK: - Vide

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Rien d'enregistré sur cette période")
                .font(.system(size: 17, weight: .medium))
            Text("Lance une catégorie avec ⌃⌥ + D, E, N, A ou Z.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }

    /// ⌘W et Échap ferment la fenêtre (l'app n'a pas de barre de menus classique pour le faire).
    private var windowShortcuts: some View {
        VStack {
            Button("Fermer", action: onClose).keyboardShortcut("w", modifiers: .command)
            Button("Fermer", action: onClose).keyboardShortcut(.cancelAction)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

// MARK: - Éléments communs

/// Une section : titre en petites capitales, fond très léger.
struct Card<Content: View>: View {
    let title: String
    var trailing: String?
    let content: Content

    init(title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

struct KPI: View {
    let label: String
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
        .accessibilityElement(children: .combine)
    }
}

/// Barre empilée + une ligne par catégorie.
struct DistributionCard: View {
    let report: StatsReport

    var body: some View {
        Card(title: "Répartition") {
            VStack(alignment: .leading, spacing: 18) {
                stackedBar
                VStack(spacing: 12) {
                    ForEach(report.shares) { share in row(share) }
                }
            }
        }
    }

    private var stackedBar: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 2
            let usable = proxy.size.width - gap * CGFloat(max(0, report.shares.count - 1))
            HStack(spacing: gap) {
                ForEach(report.shares) { share in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(share.category.color)
                        .frame(width: max(3, usable * share.share))
                }
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true) // la liste dessous dit la même chose
    }

    private func row(_ share: CategoryShare) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Circle().fill(share.category.color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(share.category.displayName)
                    .font(.system(size: 13, weight: .medium))
                if let part = report.dominantDayPart(for: share.category) {
                    Text("surtout \(part.displayName)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(DurationFormat.short(share.duration))
                .font(.system(size: 13))
                .monospacedDigit()
            Text(percentText(share.share))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func percentText(_ share: Double) -> String {
        let percent = Int((share * 100).rounded())
        return percent == 0 ? "< 1 %" : "\(percent) %"
    }
}
