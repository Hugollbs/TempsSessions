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
/// `advance` : le temps passe vraiment (heure murale ET horloge monotone).
/// `jump` : seule l'heure du Mac change (réglage manuel, correction réseau), le temps ne passe pas.
final class FakeClock {
    var date = Date(timeIntervalSince1970: 1_000_000)
    var uptime: TimeInterval = 500
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds); uptime += seconds }
    func jump(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

final class SessionTrackerTests: XCTestCase {
    private var clock: FakeClock!
    private var storage: MemoryStorage!
    private var tracker: SessionTracker!

    override func setUpWithError() throws {
        clock = FakeClock()
        storage = MemoryStorage()
        tracker = try SessionTracker(storage: storage, now: { [clock] in clock!.date },
                                     uptime: { [clock] in clock!.uptime })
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
        clock.jump(-500) // l'heure du Mac recule (le temps réel, lui, ne recule jamais)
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

    // MARK: - Horloge qui saute (réglage manuel, correction réseau)
    // 1.1.1 : un recul effaçait le temps vécu. 1.1.2 (1re correction) : une avance devenait permanente.
    // La durée vient maintenant de l'horloge monotone, que les changements d'heure ne touchent pas.

    func testUnReculDHorlogeNeFaitPasPerdreLeTempsVecu() {
        tracker.start(.ae)
        clock.advance(600)
        tracker.heartbeat()
        clock.jump(-3_600)
        tracker.heartbeat()
        guard case let .stopped(session) = tracker.stop() else { return XCTFail("attendu .stopped") }
        XCTAssertEqual(session.end?.timeIntervalSince(session.start), 600)
    }

    func testUneAvanceDHorlogeCorrigeeNeGonflePasLaSession() {
        // Scénario du relecteur : l'heure saute d'un an en avant puis est corrigée.
        tracker.start(.ae)
        clock.advance(300)
        clock.jump(365 * 86_400)
        tracker.heartbeat()
        clock.jump(-365 * 86_400)
        clock.advance(300)
        guard case let .stopped(session) = tracker.stop() else { return XCTFail("attendu .stopped") }
        XCTAssertEqual(session.end?.timeIntervalSince(session.start), 600, "10 min, pas un an")
    }

    func testApresUneAvanceCorrigeeLesSessionsSuivantesCommencentMaintenant() {
        tracker.start(.ae)
        clock.jump(365 * 86_400)
        tracker.heartbeat()
        clock.jump(-365 * 86_400)
        tracker.start(.n7)
        XCTAssertEqual(tracker.current?.start, clock.date, "la mesure ne reste pas bloquée dans le futur")
    }

    func testLeSigneDeVieSuitLeTempsReellementEcoule() {
        tracker.start(.ae)
        clock.advance(120)
        clock.jump(7_200)
        tracker.heartbeat()
        let session = tracker.current!
        XCTAssertEqual(session.lastSeen.timeIntervalSince(session.start), 120,
                       "réparation après plantage : on ne compte que le temps vraiment vécu")
    }

    func testLaSessionSuivanteEstMesureeJusteApresUnSautDHeure() {
        tracker.start(.ae)
        clock.advance(600)
        clock.jump(3_600)
        tracker.start(.n7)
        clock.advance(300)
        guard case let .stopped(n7) = tracker.stop() else { return XCTFail("attendu .stopped") }
        XCTAssertEqual(n7.end?.timeIntervalSince(n7.start), 300)
    }

    /// Comportement ACCEPTÉ et documenté (README) : après un recul d'heure, la session suivante
    /// commence à l'heure du Mac et peut chevaucher la précédente, au plus de la durée du recul.
    func testApresUnReculLeChevauchementEstBorneParLeRecul() throws {
        tracker.start(.ae)
        clock.advance(600)
        clock.jump(-120)
        tracker.start(.n7)
        let finAE = try XCTUnwrap(tracker.sessions[0].end)
        let debutN7 = tracker.sessions[1].start
        XCTAssertEqual(finAE.timeIntervalSince(debutN7), 120, "chevauchement = recul de 2 min, pas plus")
    }

    func testLaDureeAfficheeEnDirectSuitLeTempsReel() {
        XCTAssertNil(tracker.currentElapsed())
        tracker.start(.ae)
        clock.advance(240)
        clock.jump(-3_600)
        XCTAssertEqual(tracker.currentElapsed(), 240, "4 min, même si l'heure du Mac a reculé")
    }
}
