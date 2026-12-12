import Foundation

/// La ligne choisie dans une liste, avec les flèches ↑ ↓. Elle boucle : ↓ sur la dernière ligne
/// revient à la première (la liste est courte, c'est plus rapide que de remonter).
public struct ListCursor: Equatable {
    public private(set) var count: Int
    public private(set) var index: Int

    public init(count: Int, index: Int = 0) {
        self.count = max(0, count)
        self.index = self.count == 0 ? 0 : min(max(0, index), self.count - 1)
    }

    public mutating func moveDown() {
        guard count > 0 else { return }
        index = (index + 1) % count
    }

    public mutating func moveUp() {
        guard count > 0 else { return }
        index = (index - 1 + count) % count
    }

    /// La liste change de taille (elle vient d'être chargée) : on garde la ligne si elle existe encore.
    public mutating func resize(to newCount: Int) {
        self = ListCursor(count: newCount, index: index)
    }

    public mutating func select(_ newIndex: Int) {
        self = ListCursor(count: count, index: newIndex)
    }
}
