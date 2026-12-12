import XCTest
@testable import TempsSessionsCore

/// Sessions liées à une étape de Project : suivi, réponse de fin de session, anciens fichiers.
final class ProjectSessionTests: XCTestCase {
    private var clock: FakeClock!
    private var storage: MemoryStorage!
    private var tracker: SessionTracker!
    private let stepA = TaskRef(projectID: 1, projectName: "Alpha", stepID: 10, stepTitle: "Lire")
    private let stepB = TaskRef(projectID: 1, projectName: "Alpha", stepID: 11, stepTitle: "Rédiger")

    override func setUpWithError() throws {
        clock = FakeClock()
        storage = MemoryStorage()
        tracker = try SessionTracker(storage: storage, now: { [clock] in clock!.date }, uptime: { [clock] in clock!.uptime })
    }

    func testRelancerLaMemeEtapeNeFaitRien() {
        tracker.start(.project, task: stepA)
        clock.advance(60)
        guard case .alreadyRunning = tracker.start(.project, task: stepA) else { return XCTFail("même étape : déjà en cours") }
        XCTAssertEqual(tracker.sessions.count, 1)
    }

    func testUneAutreEtapeFermeLaPrecedente() throws {
        tracker.start(.project, task: stepA)
        clock.advance(600)
        let change = tracker.start(.project, task: stepB)
        guard case let .started(session, previous) = change else { return XCTFail("autre étape : nouvelle session") }
        XCTAssertEqual(session.task, stepB)
        XCTAssertEqual(previous?.task, stepA)
        XCTAssertEqual(previous?.duration(at: clock.date), 600)
        XCTAssertEqual(tracker.sessions.filter(\.isRunning).count, 1)
    }

    func testLaReponseDeFinDeSessionEstEnregistree() throws {
        tracker.start(.project, task: stepA)
        clock.advance(60)
        guard case let .stopped(closed) = tracker.stop() else { return XCTFail() }
        tracker.setOutcome(.done, forSession: closed.id)
        XCTAssertEqual(storage.stored.first?.outcome, .done)
        tracker.markReported(sessionID: closed.id)
        XCTAssertEqual(storage.stored.first?.reportedToProject, true)
    }

    func testReponseSurUneSessionInconnueNeFaitRien() {
        tracker.start(.project, task: stepA)
        let saves = storage.saveCount
        tracker.setOutcome(.done, forSession: UUID())
        tracker.markReported(sessionID: UUID())
        XCTAssertEqual(storage.saveCount, saves)
    }

    // MARK: - Fichier de données

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("temps-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testUnAncienFichierSansTacheSeRelitToujours() throws {
        let directory = try temporaryDirectory()
        let old = #"[{"id":"6F1B3C2A-1111-4222-8333-444455556666","category":"n7","start":"2026-12-01T08:00:00Z","end":"2026-12-01T09:00:00Z","lastSeen":"2026-12-01T09:00:00Z"}]"#
        try Data(old.utf8).write(to: directory.appendingPathComponent("sessions.json"))
        let sessions = try JSONFileStorage(directory: directory).load()
        XCTAssertEqual(sessions.count, 1)
        XCTAssertNil(sessions[0].task)
        XCTAssertNil(sessions[0].outcome)
    }

    func testTacheEtReponseSurviventAuDisque() throws {
        let storage = JSONFileStorage(directory: try temporaryDirectory())
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = Session(category: .project, start: start, end: start.addingTimeInterval(300), task: stepA)
        session.outcome = .toResume
        try storage.save([session])
        let loaded = try storage.load()
        XCTAssertEqual(loaded.first?.task, stepA)
        XCTAssertEqual(loaded.first?.outcome, .toResume)
        XCTAssertEqual(loaded.first?.category, .project)
    }
}
