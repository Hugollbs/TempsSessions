import XCTest
@testable import TempsSessionsCore

final class InstanceLockTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TempsSessionsLock-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        // Supprime uniquement le dossier créé par ce test.
        try? FileManager.default.removeItem(at: directory)
    }

    func testUneSecondeInstanceSurLeMemeDossierEstRefusee() throws {
        let first = try InstanceLock.acquire(directory: directory)
        XCTAssertNotNil(first)
        XCTAssertNil(try InstanceLock.acquire(directory: directory))
        withExtendedLifetime(first) {}
    }

    func testLeVerrouEstLibereQuandLaPremiereInstanceDisparait() throws {
        var first: InstanceLock? = try InstanceLock.acquire(directory: directory)
        XCTAssertNotNil(first)
        first = nil
        XCTAssertNotNil(try InstanceLock.acquire(directory: directory))
    }

    func testDeuxDossiersDifferentsNeSeBloquentPas() throws {
        let other = directory.appendingPathComponent("autre")
        let first = try InstanceLock.acquire(directory: directory)
        let second = try InstanceLock.acquire(directory: other)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        withExtendedLifetime((first, second)) {}
    }

    /// Avant la 1.1.2, toute erreur affichait « déjà lancée » : le message était faux.
    func testUnDossierImpossibleACreerEstUneErreurPasUneAutreInstance() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let unFichier = directory.appendingPathComponent("fichier")
        try Data().write(to: unFichier)
        XCTAssertThrowsError(try InstanceLock.acquire(directory: unFichier.appendingPathComponent("donnees")))
    }
}
