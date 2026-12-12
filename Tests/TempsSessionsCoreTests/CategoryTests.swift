import XCTest
@testable import TempsSessionsCore

final class CategoryTests: XCTestCase {
    func testLesLettresDeRaccourciSontUniques() {
        // Deux catégories (ou la lettre de stop) sur la même touche : un des deux ne marcherait jamais.
        let lettres = SessionCategory.allCases.map(\.shortcutLetter) + [stopShortcutLetter]
        XCTAssertEqual(Set(lettres).count, lettres.count)
    }

    func testLesCouleursSontDistinctes() {
        let couleurs = SessionCategory.allCases.map(\.colorHex)
        XCTAssertEqual(Set(couleurs).count, couleurs.count)
    }

    func testLesRawValuesSontStables() {
        // Ces valeurs sont dans le fichier de données : les changer casse l'historique.
        // « project » a été ajoutée en 1.2.0, à la fin : les quatre premières ne doivent jamais bouger.
        XCTAssertEqual(SessionCategory.allCases.map(\.rawValue), ["divertissement", "echecs", "n7", "ae", "project"])
    }
}
