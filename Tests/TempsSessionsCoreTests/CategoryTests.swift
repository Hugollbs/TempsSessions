import XCTest
@testable import TempsSessionsCore

final class CategoryTests: XCTestCase {
    func testLesLettresDeRaccourciSontUniques() {
        // Deux catégories (ou la lettre de stop) sur la même touche : un des deux ne marcherait jamais.
        let lettres = Category.allCases.map(\.shortcutLetter) + [stopShortcutLetter]
        XCTAssertEqual(Set(lettres).count, lettres.count)
    }

    func testLesCouleursSontDistinctes() {
        let couleurs = Category.allCases.map(\.colorHex)
        XCTAssertEqual(Set(couleurs).count, couleurs.count)
    }

    func testLesRawValuesSontStables() {
        // Ces valeurs sont dans le fichier de données : les changer casse l'historique.
        XCTAssertEqual(Category.allCases.map(\.rawValue), ["divertissement", "echecs", "n7", "ae", "clubZik"])
    }
}
