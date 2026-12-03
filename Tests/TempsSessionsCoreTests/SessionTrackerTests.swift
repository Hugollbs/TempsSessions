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
        tracker.start(.ae)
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

    func testHorlogeQuiReculeNeDonneJamaisUneFinAvantLeDebut() throws {
        tracker.start(.divertissement)
        clock.advance(-500) // ex. changement d'heure ou réglage manuel
        tracker.stop()
        let session = tracker.sessions[0]
        // `duration` est déjà bornée à 0 : on vérifie donc la date de fin elle-même.
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(session.end), session.start)
    }

    func testHeartbeatSansSessionNeSauvegardePas() {
        tracker.heartbeat()
        XCTAssertEqual(storage.saveCount, 0)
    }

    func testReparationDePlusieursSessionsOuvertesEtLastSeenAvantStart() throws {
        let start = Date(timeIntervalSince1970: 9_000)
        let weird = Session(category: .ae, start: start, end: nil, lastSeen: start.addingTimeInterval(-60))
        let other = Session(category: .n7, start: start.addingTimeInterval(10), end: nil,
                            lastSeen: start.addingTimeInterval(100))
        let storage = MemoryStorage([weird, other])
        let tracker = try SessionTracker(storage: storage, now: { start })

        XCTAssertNil(tracker.current)
        XCTAssertEqual(tracker.sessions[0].end, start, "jamais avant le début")
        XCTAssertEqual(tracker.sessions[1].end, start.addingTimeInterval(100))
    }

    func testUneErreurDeSauvegardeDeLaReparationEstSignalee() throws {
        struct DiskFull: Error {}
        final class FailingStorage: SessionStorage {
            let sessions: [Session]
            init(_ sessions: [Session]) { self.sessions = sessions }
            func load() throws -> [Session] { sessions }
            func save(_ sessions: [Session]) throws { throw DiskFull() }
        }
        let start = Date(timeIntervalSince1970: 1_000)
        var reported: Error?
        _ = try SessionTracker(storage: FailingStorage([Session(category: .echecs, start: start)]),
                               now: { start }, onSaveError: { reported = $0 })
        XCTAssertTrue(reported is DiskFull)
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

    // MARK: - Horloge qui recule (réglage manuel, correction réseau) — bug trouvé en 1.1.1

    func testUneHorlogeQuiReculeNeFaitPasPerdreLeTempsDejaVecu() {
        tracker.start(.ae)
        clock.advance(600)
        tracker.heartbeat()
        clock.advance(-3_600) // l'heure du Mac recule d'une heure
        tracker.heartbeat()
        let change = tracker.stop()

        guard case let .stopped(session) = change else { return XCTFail("attendu .stopped") }
        XCTAssertEqual(session.end?.timeIntervalSince(session.start), 600, "les 10 min déjà vécues sont gardées")
    }

    func testUneHorlogeQuiReculeNeCreePasDeChevauchement() throws {
        tracker.start(.ae)
        clock.advance(600)
        tracker.heartbeat()
        clock.advance(-3_600)
        tracker.start(.n7)

        let ae = tracker.sessions[0]
        let n7 = tracker.sessions[1]
        let finAE = try XCTUnwrap(ae.end)
        XCTAssertGreaterThanOrEqual(n7.start, finAE, "N7 ne commence pas avant la fin d'AE")
        XCTAssertGreaterThanOrEqual(n7.lastSeen, n7.start)
    }
}
