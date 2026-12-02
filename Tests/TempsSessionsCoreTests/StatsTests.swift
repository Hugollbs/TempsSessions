import XCTest
@testable import TempsSessionsCore

final class StatsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2 // lundi
        return calendar
    }()

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    func testAdditionneLesSessionsDeLaMemeCategorie() {
        let day = DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z"))
        let sessions = [
            Session(category: .echecs, start: date("2026-12-02T10:00:00Z"), end: date("2026-12-02T10:30:00Z")),
            Session(category: .echecs, start: date("2026-12-02T14:00:00Z"), end: date("2026-12-02T14:15:00Z")),
            Session(category: .n7, start: date("2026-12-02T16:00:00Z"), end: date("2026-12-02T17:00:00Z")),
        ]
        let totals = Stats.totals(of: sessions, in: day, now: date("2026-12-02T20:00:00Z"))
        XCTAssertEqual(totals[.echecs], 45 * 60)
        XCTAssertEqual(totals[.n7], 3600)
        XCTAssertNil(totals[.ae])
    }

    func testSessionAChevalSurMinuitEstCoupee() {
        let day = DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z"))
        let sessions = [Session(category: .clubZik, start: date("2026-12-01T23:30:00Z"),
                                end: date("2026-12-02T00:20:00Z"))]
        let totals = Stats.totals(of: sessions, in: day, now: date("2026-12-02T12:00:00Z"))
        XCTAssertEqual(totals[.clubZik], 20 * 60, "seules les 20 min d'après minuit comptent")
    }

    func testSessionEnCoursCompteJusquAMaintenant() {
        let day = DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z"))
        let sessions = [Session(category: .ae, start: date("2026-12-02T09:00:00Z"))]
        let totals = Stats.totals(of: sessions, in: day, now: date("2026-12-02T09:45:00Z"))
        XCTAssertEqual(totals[.ae], 45 * 60)
    }

    func testListeVideDonneAucunTotal() {
        let day = Stats.today(calendar: calendar, now: date("2026-12-02T12:00:00Z"))
        XCTAssertTrue(Stats.totals(of: [], in: day, now: date("2026-12-02T12:00:00Z")).isEmpty)
    }

    func testIntervalleDeLaSemaineCommenceLeLundi() {
        // Le 2 décembre 2026 est un mercredi.
        let week = Stats.thisWeek(calendar: calendar, now: date("2026-12-02T12:00:00Z"))
        XCTAssertEqual(week.start, date("2026-11-30T00:00:00Z"))
    }

    func testFormatDesDurees() {
        XCTAssertEqual(DurationFormat.short(20), "< 1 min")
        XCTAssertEqual(DurationFormat.short(60), "1 min")
        XCTAssertEqual(DurationFormat.short(42 * 60 + 30), "42 min")
        XCTAssertEqual(DurationFormat.short(3600), "1 h 00")
        XCTAssertEqual(DurationFormat.short(3600 + 5 * 60), "1 h 05")
    }
}
