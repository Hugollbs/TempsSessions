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

    func testUneSecondeInstanceSurLeMemeDossierEstRefusee() {
        let first = InstanceLock(directory: directory)
        XCTAssertNotNil(first)
        XCTAssertNil(InstanceLock(directory: directory))
        withExtendedLifetime(first) {}
    }

    func testLeVerrouEstLibereQuandLaPremiereInstanceDisparait() {
        var first: InstanceLock? = InstanceLock(directory: directory)
        XCTAssertNotNil(first)
        first = nil
        XCTAssertNotNil(InstanceLock(directory: directory))
    }

    func testDeuxDossiersDifferentsNeSeBloquentPas() {
        let other = directory.appendingPathComponent("autre")
        let first = InstanceLock(directory: directory)
        let second = InstanceLock(directory: other)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        withExtendedLifetime((first, second)) {}
    }
}
