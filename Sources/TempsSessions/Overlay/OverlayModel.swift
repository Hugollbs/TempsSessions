import SwiftUI
import TempsSessionsCore

/// Une ligne du panneau.
struct OverlayRow: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    /// Texte à droite (la charge par jour, par exemple).
    let trailing: String?
    /// Symbole SF affiché devant la ligne.
    let symbol: String
    let tint: Color
    /// Couleur de la surbrillance quand la ligne est sélectionnée (celle du projet). `nil` : blanc discret.
    var accent: Color? = nil
}

/// Ce que le panneau affiche. Indépendant de la fenêtre : on peut le rendre en image pour le vérifier.
@MainActor
final class OverlayModel: ObservableObject {
    enum State: Equatable {
        case loading
        case message(String)
        case rows([OverlayRow])
    }

    @Published var title = "Project"
    @Published var subtitle: String?
    @Published var state: State = .loading
    @Published var footer = ""
    @Published var cursor = ListCursor(count: 0)

    func show(title: String, subtitle: String?, state: State, footer: String, selected: Int = 0) {
        self.title = title
        self.subtitle = subtitle
        self.state = state
        self.footer = footer
        if case let .rows(rows) = state {
            cursor = ListCursor(count: rows.count, index: selected)
        } else {
            cursor = ListCursor(count: 0)
        }
    }

    var rowCount: Int {
        if case let .rows(rows) = state { return rows.count }
        return 0
    }
}

/// Dimensions du panneau : la fenêtre est calculée au plus juste pour ne pas bloquer les clics autour.
enum OverlayLayout {
    static let width: CGFloat = 372
    static let rowHeight: CGFloat = 46
    static let headerHeight: CGFloat = 58
    static let footerHeight: CGFloat = 30
    static let messageHeight: CGFloat = 54
    static let verticalPadding: CGFloat = 12
    static let topInset: CGFloat = 8
    static let trailingInset: CGFloat = 14
    /// Marge pour l'ombre autour de la carte.
    static let shadowMargin: CGFloat = 20

    /// Au-delà, la liste défile : 17 projets × 46 pt dépasseraient d'un petit écran.
    static let maxVisibleRows = 9

    static func visibleRows(_ rows: Int) -> Int { min(rows, maxVisibleRows) }

    static func cardHeight(rows: Int) -> CGFloat {
        let body = rows > 0 ? CGFloat(visibleRows(rows)) * rowHeight : messageHeight
        return headerHeight + body + footerHeight + verticalPadding
    }

    static func panelSize(rows: Int) -> CGSize {
        CGSize(width: width + shadowMargin * 2, height: cardHeight(rows: rows) + shadowMargin * 2)
    }
}
