import XCTest
@testable import TempsSessionsCore

final class StatsReportTests: XCTestCase {
    /// Calendrier fixe (UTC, semaine du lundi) : les tests ne dépendent pas de la machine.
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func session(_ category: SessionCategory, _ start: String, _ end: String?) -> Session {
        Session(category: category, start: date(start), end: end.map(date))
    }

    /// Semaine du lundi 30 novembre au dimanche 6 décembre 2026.
    private var week: DateInterval { DateInterval(start: date("2026-11-30T00:00:00Z"), end: date("2026-12-07T00:00:00Z")) }
    private let wednesdayNoon = "2026-12-02T12:00:00Z"

    private func report(_ sessions: [Session], interval: DateInterval? = nil, now: String? = nil) -> StatsReport {
        StatsReport.make(sessions: sessions, interval: interval ?? week, now: date(now ?? wednesdayNoon), calendar: calendar)
    }

    // MARK: - Totaux

    func testTotauxPartsEtNombreDeSessions() {
        let report = report([
            session(.echecs, "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z"),
            session(.echecs, "2026-12-01T14:00:00Z", "2026-12-01T14:30:00Z"),
            session(.n7, "2026-12-02T09:00:00Z", "2026-12-02T09:30:00Z"),
        ])
        XCTAssertEqual(report.total, 7_200)
        XCTAssertEqual(report.sessionCount, 3)
        XCTAssertEqual(report.shares.map(\.category), [.echecs, .n7], "triées de la plus longue à la plus courte")
        XCTAssertEqual(report.shares[0].share, 0.75, accuracy: 0.0001)
        XCTAssertEqual(report.averageSession, 2_400)
        XCTAssertEqual(report.topCategory?.category, .echecs)
    }

    func testPeriodeSansDonneesNePlantePasEtGardeSesBarres() {
        let report = report([])
        XCTAssertEqual(report.total, 0)
        XCTAssertEqual(report.sessionCount, 0)
        XCTAssertTrue(report.shares.isEmpty)
        XCTAssertEqual(report.buckets.count, 7, "7 jours dans la semaine, même vides")
        XCTAssertEqual(report.averageSession, 0)
        XCTAssertNil(report.peakSlot)
        XCTAssertNil(report.bestBucket)
        XCTAssertNil(report.longest)
    }

    func testSessionEnCoursCompteJusquAMaintenantEtPasAuDela() {
        let report = report([session(.ae, "2026-12-02T11:00:00Z", nil)])
        XCTAssertEqual(report.total, 3_600, "de 11 h à 12 h (maintenant)")
    }

    func testSessionHorsPeriodeEstIgnoree() {
        let report = report([session(.ae, "2026-11-20T10:00:00Z", "2026-11-20T11:00:00Z")])
        XCTAssertEqual(report.total, 0)
        XCTAssertEqual(report.sessionCount, 0)
    }

    // MARK: - Barres d'évolution

    func testSessionAChevalSurMinuitEstRepartieSurDeuxJours() {
        let report = report([session(.clubZik, "2026-12-01T23:30:00Z", "2026-12-02T00:20:00Z")])
        let tuesday = report.buckets.first { $0.start == date("2026-12-01T00:00:00Z") }
        let wednesday = report.buckets.first { $0.start == date("2026-12-02T00:00:00Z") }
        XCTAssertEqual(tuesday?.total, 1_800)
        XCTAssertEqual(wednesday?.total, 1_200)
        XCTAssertEqual(report.sessionCount, 1, "c'est une seule session")
        XCTAssertEqual(report.activeDays, 2)
    }

    func testMeilleureBarre() {
        let report = report([
            session(.echecs, "2026-12-01T10:00:00Z", "2026-12-01T10:10:00Z"),
            session(.echecs, "2026-12-02T10:00:00Z", "2026-12-02T11:00:00Z"),
        ])
        XCTAssertEqual(report.bestBucket?.start, date("2026-12-02T00:00:00Z"))
        XCTAssertEqual(report.bestBucket?.total, 3_600)
    }

    func testTailleDesBarresSuitLaLongueurDeLaPeriode() {
        func size(days: Int) -> BucketSize {
            let start = date("2026-01-01T00:00:00Z")
            let interval = DateInterval(start: start, duration: Double(days) * 86_400)
            return StatsReport.make(sessions: [], interval: interval, now: start, calendar: calendar).bucketSize
        }
        XCTAssertEqual(size(days: 7), .day)
        XCTAssertEqual(size(days: 30), .day)
        XCTAssertEqual(size(days: 90), .week)
        XCTAssertEqual(size(days: 400), .month)
    }

    // MARK: - Rythmes

    func testHeatmapEtCreneauDePointe() {
        // Lundi 30 novembre, 10 h 30 → 11 h 30 : une demi-heure dans chaque créneau.
        let report = report([session(.n7, "2026-11-30T10:30:00Z", "2026-11-30T11:30:00Z")])
        XCTAssertEqual(report.heatmap[0][10], 1_800)
        XCTAssertEqual(report.heatmap[0][11], 1_800)
        XCTAssertEqual(report.heatmap[0][12], 0)
        XCTAssertEqual(report.peakSlot?.weekdayIndex, 0, "lundi = premier jour")
        XCTAssertEqual(report.peakSlot?.hour, 10, "à égalité, le premier créneau gagne")
    }

    func testMomentDeLaJourneeDominantParCategorie() {
        let report = report([
            session(.echecs, "2026-12-01T21:00:00Z", "2026-12-01T22:00:00Z"),
            session(.echecs, "2026-12-02T08:00:00Z", "2026-12-02T08:10:00Z"),
            session(.n7, "2026-12-02T09:00:00Z", "2026-12-02T10:00:00Z"),
        ])
        XCTAssertEqual(report.dominantDayPart(for: .echecs), .evening)
        XCTAssertEqual(report.dominantDayPart(for: .n7), .morning)
        XCTAssertNil(report.dominantDayPart(for: .ae))
    }

    func testBornesDesMomentsDeLaJournee() {
        XCTAssertEqual(DayPart.of(hour: 4), .night)
        XCTAssertEqual(DayPart.of(hour: 5), .morning)
        XCTAssertEqual(DayPart.of(hour: 11), .morning)
        XCTAssertEqual(DayPart.of(hour: 12), .afternoon)
        XCTAssertEqual(DayPart.of(hour: 18), .evening)
        XCTAssertEqual(DayPart.of(hour: 0), .night)
    }

    // MARK: - Autres chiffres

    func testSessionLaPlusLongue() throws {
        let report = report([
            session(.echecs, "2026-12-01T10:00:00Z", "2026-12-01T10:10:00Z"),
            session(.ae, "2026-12-02T09:00:00Z", "2026-12-02T10:30:00Z"),
        ])
        let longest = try XCTUnwrap(report.longest)
        XCTAssertEqual(longest.session.category, .ae)
        XCTAssertEqual(longest.duration, 5_400)
    }

    func testUnEssaiDeQuelquesSecondesNeFaitPasUnJourActif() {
        let report = report([session(.echecs, "2026-12-01T10:00:00Z", "2026-12-01T10:00:30Z")])
        XCTAssertEqual(report.activeDays, 0)
        XCTAssertEqual(report.sessionCount, 1, "mais la session existe bien")
    }

    func testJoursEcoulesIgnoreLesJoursAVenir() {
        // Mercredi midi : lundi, mardi, mercredi.
        XCTAssertEqual(report([]).elapsedDays, 3)
        XCTAssertEqual(report([], now: "2026-12-20T00:00:00Z").elapsedDays, 7)
        XCTAssertEqual(report([], now: "2026-11-01T00:00:00Z").elapsedDays, 0, "période entièrement à venir")
    }

    // MARK: - Séries

    private func daily(_ days: [String]) -> [Session] {
        days.map { session(.echecs, "\($0)T10:00:00Z", "\($0)T10:30:00Z") }
    }

    func testSerieEnCoursEtMeilleureSerie() {
        let sessions = daily(["2026-11-20", "2026-11-21", "2026-11-22", "2026-11-23", "2026-12-01", "2026-12-02"])
        let streaks = StatsReport.streaks(sessions: sessions, now: date(wednesdayNoon), calendar: calendar)
        XCTAssertEqual(streaks.current, 2)
        XCTAssertEqual(streaks.best, 4)
    }

    func testLaSerieSurvitSiAujourdhuiNEstPasEncoreCommence() {
        let sessions = daily(["2026-11-30", "2026-12-01"])
        let streaks = StatsReport.streaks(sessions: sessions, now: date(wednesdayNoon), calendar: calendar)
        XCTAssertEqual(streaks.current, 2, "mercredi n'a rien, mais la journée n'est pas finie")
    }

    func testLaSerieEstCasseeApresUnJourVideComplet() {
        let sessions = daily(["2026-11-29", "2026-11-30"]) // rien mardi ni mercredi
        let streaks = StatsReport.streaks(sessions: sessions, now: date(wednesdayNoon), calendar: calendar)
        XCTAssertEqual(streaks.current, 0)
        XCTAssertEqual(streaks.best, 2)
    }

    func testSerieSansHistorique() {
        XCTAssertEqual(StatsReport.streaks(sessions: [], now: date(wednesdayNoon), calendar: calendar),
                       Streaks(current: 0, best: 0))
    }

    func testEvolutionEnPourcentage() throws {
        XCTAssertEqual(try XCTUnwrap(StatsReport.percentChange(from: 100, to: 118)), 0.18, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(StatsReport.percentChange(from: 200, to: 100)), -0.5, accuracy: 0.0001)
        XCTAssertNil(StatsReport.percentChange(from: 0, to: 100), "pas de division par zéro")
    }
}
