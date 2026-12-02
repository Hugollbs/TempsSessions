import XCTest
@testable import TempsSessionsCore

final class JSONFileStorageTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        // Dossier unique dans le dossier temporaire du système, jamais dans les vraies données.
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TempsSessionsTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        // Supprime uniquement le dossier créé par ce test.
        try? FileManager.default.removeItem(at: directory)
    }

    func testFichierAbsentDonneUneListeVide() throws {
        XCTAssertEqual(try JSONFileStorage(directory: directory).load(), [])
    }

    func testAllerRetourConserveLesSessions() throws {
        let storage = JSONFileStorage(directory: directory)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sessions = [
            Session(category: .echecs, start: start, end: start.addingTimeInterval(1800)),
            Session(category: .n7, start: start.addingTimeInterval(1800)),
        ]
        try storage.save(sessions)

        XCTAssertEqual(try JSONFileStorage(directory: directory).load(), sessions)
    }

    func testFichierCorrompuEstMisDeCoteEtNonEcrase() throws {
        let storage = JSONFileStorage(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: storage.fileURL)

        XCTAssertEqual(try storage.load(), [])
        let backup = try XCTUnwrap(storage.recoveredBackupURL)
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "pas du json")
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.fileURL.path))
    }

    func testVariableDEnvironnementChangeLeDossier() {
        let url = JSONFileStorage.defaultDirectory(environment: ["TEMPS_DATA_DIR": "/tmp/essai"])
        XCTAssertEqual(url.path, "/tmp/essai")
    }
}
