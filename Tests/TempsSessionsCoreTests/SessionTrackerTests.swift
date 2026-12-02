import XCTest
@testable import TempsSessionsCore

/// Stockage en mémoire : pas de disque, tests rapides.
final class MemoryStorage: SessionStorage {
    var stored: [Session]
    var saveCount = 0
    init(_ sessions: [Session] = []) { stored = sessions }
    func load() throws -> [Session] { stored }
    func save(_ sessions: [Session]) throws { stored = sessions; saveCount += 1 }
}

/// Horloge que le test fait avancer à la main.
final class FakeClock {
    var date = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

final class SessionTrackerTests: XCTestCase {
    private var clock: FakeClock!
    private var storage: MemoryStorage!
    private var tracker: SessionTracker!

    override func setUpWithError() throws {
        clock = FakeClock()
        storage = MemoryStorage()
        tracker = try SessionTracker(storage: storage, now: { [clock] in clock!.date })
    }

    func testDemarrerOuvreUneSession() {
        let change = tracker.start(.echecs)
        guard case let .started(session, previous) = change else { return XCTFail("attendu .started") }
        XCTAssertEqual(session.category, .echecs)
        XCTAssertNil(previous)
        XCTAssertEqual(tracker.current?.category, .echecs)
    }

    func testChangerDeCategorieFermeLaPrecedente() {
        tracker.start(.echecs)
        clock.advance(600)
        let change = tracker.start(.n7)

        guard case let .started(_, previous) = change else { return XCTFail("attendu .started") }
        XCTAssertEqual(previous?.category, .echecs)
        XCTAssertEqual(previous?.duration(at: clock.date), 600)
        XCTAssertEqual(tracker.sessions.filter(\.isRunning).count, 1, "jamais deux sessions ouvertes")
        XCTAssertEqual(tracker.current?.category, .n7)
    }

    func testRelancerLaMemeCategorieNeCoupePasLaSession() {
        tracker.start(.ae)
        clock.advance(300)
        let change = tracker.start(.ae)

        guard case .alreadyRunning = change else { return XCTFail("attendu .alreadyRunning") }
        XCTAssertEqual(tracker.sessions.count, 1)
        XCTAssertTrue(tracker.sessions[0].isRunning)
    }

    func testArreterFermeSansRienOuvrir() {
        tracker.start(.clubZik)
        clock.advance(120)
        let change = tracker.stop()

        guard case let .stopped(session) = change else { return XCTFail("attendu .stopped") }
        XCTAssertEqual(session.duration(at: clock.date), 120)
        XCTAssertNil(tracker.current)
    }

    func testArreterSansSessionNeFaitRien() {
        XCTAssertEqual(tracker.stop(), .nothingToStop)
        XCTAssertEqual(storage.saveCount, 0)
    }

    func testHorlogeQuiReculeDonneUneDureeNulleJamaisNegative() {
        tracker.start(.divertissement)
        clock.advance(-500) // ex. changement d'heure ou réglage manuel
        tracker.stop()
        XCTAssertEqual(tracker.sessions[0].duration(at: clock.date), 0)
    }

    func testChaqueActionEstSauvegardee() {
        tracker.start(.echecs)
        tracker.start(.n7)
        tracker.stop()
        XCTAssertEqual(storage.saveCount, 3)
        XCTAssertEqual(storage.stored.count, 2)
    }

    func testSessionOuverteApresPlantageEstTermineeAuDernierSigneDeVie() throws {
        let start = Date(timeIntervalSince1970: 5_000)
        let crashed = Session(category: .echecs, start: start, end: nil,
                              lastSeen: start.addingTimeInterval(900))
        let storage = MemoryStorage([crashed])
        // L'app est relancée 8 h plus tard : la session ne doit pas durer 8 h.
        let later = start.addingTimeInterval(8 * 3600)
        let tracker = try SessionTracker(storage: storage, now: { later })

        XCTAssertNil(tracker.current)
        XCTAssertEqual(tracker.sessions[0].end, start.addingTimeInterval(900))
        XCTAssertEqual(storage.stored[0].end, start.addingTimeInterval(900), "réparation sauvegardée")
    }

    func testHeartbeatMetAJourLeDernierSigneDeVie() {
        tracker.start(.n7)
        clock.advance(60)
        tracker.heartbeat()
        XCTAssertEqual(tracker.current?.lastSeen, clock.date)
    }
}
