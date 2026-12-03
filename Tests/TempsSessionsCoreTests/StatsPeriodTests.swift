import XCTest
@testable import TempsSessionsCore

final class StatsPeriodTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    /// Mercredi 2 décembre 2026, 12 h.
    private var now: Date { date("2026-12-02T12:00:00Z") }

    private func interval(_ period: StatsPeriod, first: Date? = nil) -> DateInterval {
        period.interval(now: now, calendar: calendar, firstSession: first)
    }

    // MARK: - Intervalles

    func testJourSemaineEtMoisEnCours() {
        XCTAssertEqual(interval(StatsPeriod(kind: .day)),
                       DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
        XCTAssertEqual(interval(StatsPeriod(kind: .week)),
                       DateInterval(start: date("2026-11-30T00:00:00Z"), end: date("2026-12-07T00:00:00Z")))
        XCTAssertEqual(interval(StatsPeriod(kind: .month)),
                       DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2027-01-01T00:00:00Z")))
    }

    func testPeriodesPrecedentes() {
        XCTAssertEqual(interval(StatsPeriod(kind: .day, offset: -1)).start, date("2026-12-01T00:00:00Z"))
        XCTAssertEqual(interval(StatsPeriod(kind: .week, offset: -1)).start, date("2026-11-23T00:00:00Z"))
        XCTAssertEqual(interval(StatsPeriod(kind: .month, offset: -1)),
                       DateInterval(start: date("2026-11-01T00:00:00Z"), end: date("2026-12-01T00:00:00Z")))
    }

    func testFenetresGlissantesIncluentAujourdhui() {
        XCTAssertEqual(interval(StatsPeriod(kind: .last7)),
                       DateInterval(start: date("2026-11-26T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
        XCTAssertEqual(interval(StatsPeriod(kind: .last30)).duration, 30 * 86_400)
    }

    func testToutCommenceAuPremierJourEnregistre() {
        let first = date("2026-10-14T18:30:00Z")
        XCTAssertEqual(interval(StatsPeriod(kind: .all), first: first),
                       DateInterval(start: date("2026-10-14T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
    }

    func testToutSansDonneesNePlantePas() {
        XCTAssertEqual(interval(StatsPeriod(kind: .all)).duration, 86_400, "juste aujourd'hui")
    }

    func testPersonnaliseInclutLeDernierJourEtAccepteLesBornesInversees() {
        let period = StatsPeriod(kind: .custom, customStart: date("2026-11-20T15:00:00Z"), customEnd: date("2026-11-10T08:00:00Z"))
        XCTAssertEqual(interval(period),
                       DateInterval(start: date("2026-11-10T00:00:00Z"), end: date("2026-11-21T00:00:00Z")))
    }

    // MARK: - Navigation

    func testOnNeVaPasDansLeFutur() {
        XCTAssertEqual(StatsPeriod(kind: .week).shifted(by: 1).offset, 0)
        XCTAssertEqual(StatsPeriod(kind: .week).shifted(by: -1).offset, -1)
        XCTAssertEqual(StatsPeriod(kind: .week, offset: -2).shifted(by: 1).offset, -1)
    }

    func testLaNavigationNeConcernePasLesAutresPeriodes() {
        // Une seule valeur comparée à elle-même : deux `StatsPeriod()` créées à quelques
        // microsecondes d'écart n'ont pas les mêmes dates par défaut (test instable avant la 1.1.2).
        let period = StatsPeriod(kind: .last7)
        XCTAssertEqual(period.shifted(by: -1), period)
        XCTAssertEqual(StatsPeriod(kind: .all).shifted(by: -1).offset, 0)
    }

    // MARK: - Comparaison

    func testLaComparaisonDeLaSemaineEnCoursSeFaitSurLaMemeDureeEcoulee() throws {
        // Mercredi 12 h = 2,5 jours écoulés depuis lundi 0 h → semaine précédente, du lundi 0 h au mercredi 12 h.
        let comparison = try XCTUnwrap(StatsPeriod(kind: .week).comparisonInterval(now: now, calendar: calendar))
        XCTAssertEqual(comparison, DateInterval(start: date("2026-11-23T00:00:00Z"), end: date("2026-11-25T12:00:00Z")))
    }

    func testLaComparaisonDUnePeriodeTermineeEstLaPeriodeComplete() throws {
        let comparison = try XCTUnwrap(StatsPeriod(kind: .week, offset: -1).comparisonInterval(now: now, calendar: calendar))
        XCTAssertEqual(comparison, DateInterval(start: date("2026-11-16T00:00:00Z"), end: date("2026-11-23T00:00:00Z")))
    }

    func testPasDeComparaisonPourToutEtComparaisonDesFenetresGlissantes() throws {
        XCTAssertNil(StatsPeriod(kind: .all).comparisonInterval(now: now, calendar: calendar))
        let comparison = try XCTUnwrap(StatsPeriod(kind: .last7).comparisonInterval(now: now, calendar: calendar))
        XCTAssertEqual(comparison.start, date("2026-11-19T00:00:00Z"))
        XCTAssertEqual(comparison.end, date("2026-11-25T12:00:00Z"), "même durée écoulée que la période en cours")
    }

    // MARK: - Libellés

    func testTitres() {
        func title(_ period: StatsPeriod) -> String { period.title(now: now, calendar: calendar) }
        XCTAssertEqual(title(StatsPeriod(kind: .day)), "Aujourd'hui")
        XCTAssertEqual(title(StatsPeriod(kind: .day, offset: -1)), "Hier")
        XCTAssertEqual(title(StatsPeriod(kind: .day, offset: -3)), "Dimanche 29 novembre")
        XCTAssertEqual(title(StatsPeriod(kind: .week)), "Cette semaine")
        XCTAssertEqual(title(StatsPeriod(kind: .week, offset: -2)), "Semaine du 16 nov.")
        XCTAssertEqual(title(StatsPeriod(kind: .month)), "Ce mois-ci")
        XCTAssertEqual(title(StatsPeriod(kind: .month, offset: -2)), "Octobre 2026")
    }

    func testTexteDesDates() {
        func text(_ period: StatsPeriod) -> String { period.rangeText(now: now, calendar: calendar) }
        XCTAssertEqual(text(StatsPeriod(kind: .day)), "2 décembre 2026")
        XCTAssertEqual(text(StatsPeriod(kind: .week)), "30 nov. – 6 déc. 2026")
    }

    // MARK: - Changements d'heure (Europe/Paris) — décalage d'1 h trouvé en 1.1.1

    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        calendar.firstWeekday = 2
        return calendar
    }

    func testJourDApresLePassageALHeureDEteCompareALaMemeHeureDHorloge() throws {
        // Lundi 30 mars 2026, 10 h à Paris (CEST, UTC+2). Dimanche 29 mars n'a duré que 23 h.
        let now = date("2026-03-30T08:00:00Z")
        let comparison = try XCTUnwrap(StatsPeriod(kind: .day).comparisonInterval(now: now, calendar: paris))
        XCTAssertEqual(comparison.start, date("2026-03-28T23:00:00Z"), "dimanche 0 h (CET)")
        XCTAssertEqual(comparison.end, date("2026-03-29T08:00:00Z"), "dimanche 10 h (CEST), pas 11 h")
    }

    func testJourDApresLePassageALHeureDHiverCompareALaMemeHeureDHorloge() throws {
        // Lundi 26 octobre 2026, 10 h à Paris (CET, UTC+1). Dimanche 25 octobre a duré 25 h.
        let now = date("2026-10-26T09:00:00Z")
        let comparison = try XCTUnwrap(StatsPeriod(kind: .day).comparisonInterval(now: now, calendar: paris))
        XCTAssertEqual(comparison.end, date("2026-10-25T09:00:00Z"), "dimanche 10 h (CET), pas 9 h")
    }

    func testSeptJoursAChevalSurLePassageALHeureDEte() throws {
        // Mardi 31 mars, 10 h CEST. Fenêtre en cours : 25 mars 0 h → 1er avril 0 h.
        let now = date("2026-03-31T08:00:00Z")
        let comparison = try XCTUnwrap(StatsPeriod(kind: .last7).comparisonInterval(now: now, calendar: paris))
        XCTAssertEqual(comparison.start, date("2026-03-17T23:00:00Z"), "18 mars 0 h (CET), à minuit pile")
        XCTAssertEqual(comparison.end, date("2026-03-24T09:00:00Z"), "24 mars 10 h (CET)")
    }
}
