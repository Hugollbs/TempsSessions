import XCTest
@testable import TempsSessionsCore

final class PomodoroTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { origin.addingTimeInterval(minutes * 60) }

    private func closed(_ category: SessionCategory, _ from: Double, _ to: Double) -> Session {
        Session(category: category, start: at(from), end: at(to))
    }

    private func running(_ category: SessionCategory, from: Double) -> Session {
        Session(category: category, start: at(from))
    }

    private func state(_ sessions: [Session], elapsed minutes: Double) -> PomodoroState? {
        Pomodoro.state(sessions: sessions, runningElapsed: minutes * 60)
    }

    func testSansSessionPasDePomodoro() {
        XCTAssertNil(state([], elapsed: 10))
    }

    func testUneSessionTerminéeNeDonnePasDePomodoro() {
        XCTAssertNil(Pomodoro.state(sessions: [closed(.n7, 0, 30)], runningElapsed: nil))
    }

    func testUneCategorieDeDetenteNeCompteoPas() {
        XCTAssertNil(state([running(.divertissement, from: 0)], elapsed: 60))
        XCTAssertNil(state([running(.ae, from: 0)], elapsed: 60))
    }

    func testDebutDeCycleIndiqueLeTempsAvantLaPause() {
        let result = state([running(.n7, from: 0)], elapsed: 12)
        XCTAssertEqual(result?.phase, .work(remaining: 38 * 60))
        XCTAssertNil(result?.breakID)
    }

    func testAu50eMinuteLaPauseEstConseillee() {
        XCTAssertEqual(state([running(.n7, from: 0)], elapsed: 50)?.phase, .rest(remaining: 10 * 60))
        XCTAssertEqual(state([running(.n7, from: 0)], elapsed: 55)?.phase, .rest(remaining: 5 * 60))
        XCTAssertNotNil(state([running(.n7, from: 0)], elapsed: 55)?.breakID)
    }

    func testApres60MinUnNouveauCycleCommence() {
        let result = state([running(.n7, from: 0)], elapsed: 60)
        XCTAssertEqual(result?.phase, .work(remaining: 50 * 60))
        XCTAssertEqual(result?.cycleIndex, 1)
    }

    func testChaquePauseAUnIdentifiantDifferent() {
        let first = state([running(.n7, from: 0)], elapsed: 52)?.breakID
        let second = state([running(.n7, from: 0)], elapsed: 112)?.breakID
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, second)
    }

    func testProjectCompteCommeDuTravail() {
        XCTAssertEqual(state([running(.project, from: 0)], elapsed: 51)?.phase, .rest(remaining: 9 * 60))
    }

    func testChangerDEtapeNeRemetPasLeCycleAZero() {
        // Session de 30 min fermée, une autre démarre aussitôt et dure 25 min : 55 min cumulées.
        let sessions = [closed(.n7, 0, 30), running(.n7, from: 30)]
        XCTAssertEqual(state(sessions, elapsed: 25)?.phase, .rest(remaining: 5 * 60))
    }

    func testUnEcartDeMoinsDe10MinNeCoupePasLaSerie() {
        // 5 min d'arrêt entre les deux : l'écart compte dans la série (la pause est du travail).
        let sessions = [closed(.n7, 0, 30), running(.n7, from: 35)]
        XCTAssertEqual(state(sessions, elapsed: 20)?.elapsed, 55 * 60)
    }

    func testUnEcartDe10MinCoupeLaSerie() {
        let sessions = [closed(.n7, 0, 40), running(.n7, from: 50)]
        let result = state(sessions, elapsed: 5)
        XCTAssertEqual(result?.elapsed, 5 * 60)
        XCTAssertEqual(result?.phase, .work(remaining: 45 * 60))
        XCTAssertEqual(result?.streakStart, at(50))
    }

    func testUneCourtePauseDivertissementNeCoupePasLaSerie() {
        let sessions = [closed(.n7, 0, 20), closed(.divertissement, 20, 25), running(.n7, from: 25)]
        XCTAssertEqual(state(sessions, elapsed: 30)?.elapsed, 55 * 60)
    }

    func testUneLonguePauseDivertissementCoupeLaSerie() {
        let sessions = [closed(.n7, 0, 20), closed(.divertissement, 20, 35), running(.n7, from: 35)]
        XCTAssertEqual(state(sessions, elapsed: 10)?.elapsed, 10 * 60)
    }

    func testPlusieursSessionsCumulees() {
        let sessions = [closed(.n7, 0, 10), closed(.project, 10, 20), closed(.n7, 20, 30), running(.n7, from: 30)]
        XCTAssertEqual(state(sessions, elapsed: 25)?.elapsed, 55 * 60)
    }

    func testLibelles() {
        let work = state([running(.n7, from: 0)], elapsed: 12)!
        XCTAssertEqual(Pomodoro.label(for: work), "pause dans 38 min")
        let almost = Pomodoro.state(sessions: [running(.n7, from: 0)], runningElapsed: 49 * 60 + 40)!
        XCTAssertEqual(Pomodoro.label(for: almost), "pause dans 1 min")
        let rest = state([running(.n7, from: 0)], elapsed: 52)!
        XCTAssertEqual(Pomodoro.label(for: rest), "⏸ pause, encore 8 min")
    }
}
