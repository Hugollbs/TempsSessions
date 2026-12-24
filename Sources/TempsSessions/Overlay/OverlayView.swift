import SwiftUI
import TempsSessionsCore

/// La carte du panneau : même style que le widget (noir arrondi, texte blanc).
struct OverlayCard: View {
    @ObservedObject var model: OverlayModel
    var onSelect: (Int) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            switch model.state {
            case .loading:
                message("Chargement…", symbol: "arrow.triangle.2.circlepath")
            case let .message(text):
                message(text, symbol: "exclamationmark.triangle")
            case let .rows(rows):
                rowsList(rows)
            }
            Text(model.footer)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: OverlayLayout.footerHeight, alignment: .bottom)
                .padding(.horizontal, 18)
        }
        .padding(.vertical, OverlayLayout.verticalPadding / 2)
        .frame(width: OverlayLayout.width)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 8)
    }

    private func rowButtons(_ rows: [OverlayRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                rowView(row, selected: index == model.cursor.index)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(index) }
            }
        }
    }

    /// Une liste courte s'affiche telle quelle ; une longue défile et suit le curseur (↑ ↓).
    @ViewBuilder
    private func rowsList(_ rows: [OverlayRow]) -> some View {
        if rows.count <= OverlayLayout.maxVisibleRows {
            rowButtons(rows)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) { rowButtons(rows) }
                    .frame(height: CGFloat(OverlayLayout.visibleRows(rows.count)) * OverlayLayout.rowHeight)
                    .onChange(of: model.cursor.index) { index in
                        guard rows.indices.contains(index) else { return }
                        proxy.scrollTo(rows[index].id)
                    }
                    .onAppear {
                        guard rows.indices.contains(model.cursor.index) else { return }
                        proxy.scrollTo(rows[model.cursor.index].id)
                    }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Circle().fill(Color(hex: SessionCategory.project.colorHex)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle = model.subtitle {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: OverlayLayout.headerHeight, alignment: .center)
    }

    private func message(_ text: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.white.opacity(0.5))
            Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: OverlayLayout.messageHeight, alignment: .center)
    }

    private func rowView(_ row: OverlayRow, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: row.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(row.tint)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(row.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let trailing = row.trailing {
                Text(trailing)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: OverlayLayout.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? (row.accent?.opacity(0.28) ?? Color.white.opacity(0.14)) : .clear)
        )
        .padding(.horizontal, 6)
    }
}

/// Racine de la fenêtre : la carte, collée en haut à droite, dans la marge de l'ombre.
struct OverlayRootView: View {
    @ObservedObject var model: OverlayModel
    var onSelect: (Int) -> Void

    var body: some View {
        OverlayCard(model: model, onSelect: onSelect)
            .padding(OverlayLayout.shadowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}
