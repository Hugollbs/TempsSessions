import XCTest
@testable import TempsSessionsCore

final class ListCursorTests: XCTestCase {
    func testLaFlecheBasBoucleSurLaPremiereLigne() {
        var cursor = ListCursor(count: 3)
        cursor.moveDown(); cursor.moveDown()
        XCTAssertEqual(cursor.index, 2)
        cursor.moveDown()
        XCTAssertEqual(cursor.index, 0)
    }

    func testLaFlecheHautBoucleSurLaDerniereLigne() {
        var cursor = ListCursor(count: 3)
        cursor.moveUp()
        XCTAssertEqual(cursor.index, 2)
    }

    func testUneListeVideNeBougePas() {
        var cursor = ListCursor(count: 0)
        cursor.moveDown(); cursor.moveUp()
        XCTAssertEqual(cursor.index, 0)
    }

    func testUnIndexHorsListeEstRamene() {
        XCTAssertEqual(ListCursor(count: 2, index: 9).index, 1)
        XCTAssertEqual(ListCursor(count: 2, index: -4).index, 0)
    }

    func testLaListeRetrecitEtLaLigneResteValide() {
        var cursor = ListCursor(count: 5, index: 4)
        cursor.resize(to: 2)
        XCTAssertEqual(cursor.index, 1)
        cursor.resize(to: 0)
        XCTAssertEqual(cursor.index, 0)
    }
}
