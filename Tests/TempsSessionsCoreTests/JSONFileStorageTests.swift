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

    // MARK: - Copie de sécurité par version

    func testLaCopieDeSecuriteConserveLeFichierTelQuel() throws {
        let storage = JSONFileStorage(directory: directory)
        try storage.save([Session(category: .echecs, start: Date(timeIntervalSince1970: 1_700_000_000),
                                  end: Date(timeIntervalSince1970: 1_700_001_800))])

        let backup = try XCTUnwrap(try storage.backupIfNeeded(version: "1.0.0"))
        XCTAssertEqual(try Data(contentsOf: backup), try Data(contentsOf: storage.fileURL))
        XCTAssertEqual(backup.lastPathComponent, "sessions-v1.0.0.json")
    }

    func testLaCopieDUneVersionNEstJamaisEcrasee() throws {
        let storage = JSONFileStorage(directory: directory)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        try storage.save([Session(category: .n7, start: start, end: start.addingTimeInterval(60))])
        let backup = try XCTUnwrap(try storage.backupIfNeeded(version: "1.0.0"))
        let original = try Data(contentsOf: backup)

        // Le fichier évolue (nouvelles sessions), puis la même version se relance.
        try storage.save([Session(category: .ae, start: start, end: start.addingTimeInterval(120))])
        XCTAssertNil(try storage.backupIfNeeded(version: "1.0.0"))
        XCTAssertEqual(try Data(contentsOf: backup), original)
    }

    func testPasDeCopieSiAucunFichier() throws {
        XCTAssertNil(try JSONFileStorage(directory: directory).backupIfNeeded(version: "1.0.0"))
    }

    func testUneVersionMalveillanteNeSortPasDuDossierDeSauvegardes() throws {
        let storage = JSONFileStorage(directory: directory)
        try storage.save([])
        let backup = try XCTUnwrap(try storage.backupIfNeeded(version: "../../evil"))
        XCTAssertEqual(backup.deletingLastPathComponent().lastPathComponent, "sauvegardes")
        XCTAssertFalse(backup.lastPathComponent.contains("/"))
    }

    // MARK: - Format figé

    /// Contenu réel d'un `sessions.json` écrit par la v1.0.0. Ne JAMAIS modifier ce texte :
    /// s'il ne se relit plus, c'est qu'une modification casse l'historique des utilisateurs.
    private let fichierDeLaVersion1_0_0 = """
    [
      {
        "category" : "echecs",
        "end" : "2026-12-02T22:47:26Z",
        "id" : "3D05BD65-BD37-4BE8-B26A-C49BFBAA37BD",
        "lastSeen" : "2026-12-02T22:47:26Z",
        "start" : "2026-12-02T22:47:25Z"
      },
      {
        "category" : "clubZik",
        "id" : "F8E6C4E5-4025-4961-BFAA-0235B43AA6D0",
        "lastSeen" : "2026-12-02T23:10:00Z",
        "start" : "2026-12-02T23:00:00Z"
      }
    ]
    """

    func testUnFichierDeLaVersion1_0_0SeRelitToujours() throws {
        let storage = JSONFileStorage(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(fichierDeLaVersion1_0_0.utf8).write(to: storage.fileURL)

        let sessions = try storage.load()
        XCTAssertNil(storage.recoveredBackupURL, "le fichier ne doit pas être jugé illisible")
        XCTAssertEqual(sessions.map(\.category), [.echecs, .ae], "« clubZik » est lue comme AE")
        XCTAssertFalse(sessions[0].isRunning)
        XCTAssertTrue(sessions[1].isRunning, "une session sans « end » est une session en cours")
        XCTAssertEqual(sessions[0].id.uuidString, "3D05BD65-BD37-4BE8-B26A-C49BFBAA37BD")
    }

    func testVariableDEnvironnementChangeLeDossier() {
        let url = JSONFileStorage.defaultDirectory(environment: ["TEMPS_DATA_DIR": "/tmp/essai"])
        XCTAssertEqual(url.path, "/tmp/essai")
    }

    func testLesSessionsClubZikDeviennentAEEtLeFichierEstReecrit() throws {
        let storage = JSONFileStorage(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(fichierDeLaVersion1_0_0.utf8).write(to: storage.fileURL)

        _ = try storage.load()
        XCTAssertEqual(storage.migratedSessionCount, 1)

        let rewritten = try String(contentsOf: storage.fileURL, encoding: .utf8)
        XCTAssertFalse(rewritten.contains("clubZik"), "le fichier ne contient plus l'ancienne catégorie")
        XCTAssertTrue(rewritten.contains("F8E6C4E5-4025-4961-BFAA-0235B43AA6D0"), "la session est conservée")

        // Un second chargement ne migre plus rien et rend les mêmes données.
        let again = try storage.load()
        XCTAssertEqual(storage.migratedSessionCount, 0)
        XCTAssertEqual(again.map(\.category), [.echecs, .ae])
        XCTAssertEqual(again[1].start, ISO8601DateFormatter().date(from: "2026-12-02T23:00:00Z"))
    }

    func testUneCategoryVraimentInconnueResteIllisibleEtEstMiseDeCote() throws {
        let storage = JSONFileStorage(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let inconnue = fichierDeLaVersion1_0_0.replacingOccurrences(of: "clubZik", with: "peinture")
        try Data(inconnue.utf8).write(to: storage.fileURL)

        XCTAssertTrue(try storage.load().isEmpty)
        XCTAssertNotNil(storage.recoveredBackupURL, "jamais écrasé : mis de côté")
    }
}
