import XCTest
@testable import TempsSessionsCore

/// L'envoi des heures à Project : quelles sessions partent, sous quelle forme, et comment on sait ce qui est arrivé.
final class ProjectWorkTests: XCTestCase {
    private var clock: FakeClock!
    private var storage: MemoryStorage!
    private var tracker: SessionTracker!
    private let step = TaskRef(projectID: 3, projectName: "IDM", stepID: 12, stepTitle: "Métamodèle")

    override func setUpWithError() throws {
        clock = FakeClock()
        storage = MemoryStorage()
        tracker = try SessionTracker(storage: storage, now: { [clock] in clock!.date }, uptime: { [clock] in clock!.uptime })
    }

    // MARK: - Quelles sessions partent

    func testUneSessionSansEtapeNeSortJamaisDeChezToi() {
        tracker.start(.n7)
        clock.advance(600)
        tracker.stop()
        XCTAssertTrue(ProjectTime.pendingWork(tracker.sessions).isEmpty, "N7 sans étape n'appartient à aucun projet")
    }

    func testUneSessionTermineeSurUneEtapePart() {
        tracker.start(.n7, task: step)
        clock.advance(1800)
        tracker.stop()
        XCTAssertEqual(ProjectTime.pendingWork(tracker.sessions).count, 1)
    }

    func testUneSessionQuiVientDeCommencerNePartPasEncore() {
        tracker.start(.n7, task: step)
        XCTAssertTrue(ProjectTime.pendingWork(tracker.sessions).isEmpty, "durée nulle : rien à dire à Project")
    }

    func testUneSessionEnCoursPartJusquAuDernierSigneDeVie() throws {
        tracker.start(.n7, task: step)
        clock.advance(120)
        tracker.heartbeat()
        clock.advance(500) // l'app n'a rien enregistré depuis : cette fin-là n'est pas connue
        let session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first)
        XCTAssertEqual(session.reportedEnd, session.start.addingTimeInterval(120))
    }

    func testCeQuiEstArriveNeRepartPas() throws {
        tracker.start(.n7, task: step)
        clock.advance(600)
        tracker.stop()
        let session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first)
        tracker.markSynced(sessionID: session.id, until: session.reportedEnd)
        XCTAssertTrue(ProjectTime.pendingWork(tracker.sessions).isEmpty)
        XCTAssertEqual(storage.stored.first?.syncedUntil, session.reportedEnd, "gardé sur disque, pour le prochain lancement")
    }

    func testUneSessionEnCoursRepartQuandElleAvance() throws {
        tracker.start(.n7, task: step)
        clock.advance(60)
        tracker.heartbeat()
        var session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first)
        tracker.markSynced(sessionID: session.id, until: session.reportedEnd)
        XCTAssertTrue(ProjectTime.pendingWork(tracker.sessions).isEmpty)
        clock.advance(60)
        tracker.heartbeat()
        session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first, "une minute de plus : à renvoyer")
        XCTAssertEqual(session.duration(at: clock.date), 120)
    }

    func testLaSessionAvanceePendantLEnvoiRepart() throws {
        tracker.start(.n7, task: step)
        clock.advance(60)
        tracker.heartbeat()
        let session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first)
        let sentEnd = session.reportedEnd
        clock.advance(60) // pendant que la requête est en vol
        tracker.heartbeat()
        tracker.markSynced(sessionID: session.id, until: sentEnd)
        XCTAssertEqual(ProjectTime.pendingWork(tracker.sessions).count, 1, "on a noté ce qui est parti, pas ce qui s'est passé depuis")
    }

    func testLesPlusAnciennesSessionsPartentEnPremier() {
        tracker.start(.n7, task: step)
        clock.advance(100)
        tracker.start(.n7, task: TaskRef(projectID: 3, projectName: "IDM", stepID: 13, stepTitle: "OCL"))
        clock.advance(100)
        tracker.stop()
        XCTAssertEqual(ProjectTime.pendingWork(tracker.sessions).map { $0.task?.stepID }, [12, 13])
    }

    func testUnAncienFichierSansSyncedUntilSeLitEtSeraEnvoye() throws {
        let json = """
        [{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","category":"n7","start":"2026-12-01T09:00:00Z","end":"2026-12-01T10:00:00Z",
          "lastSeen":"2026-12-01T10:00:00Z","task":{"projectID":3,"projectName":"IDM","stepID":12,"stepTitle":"Métamodèle"}}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let sessions = try decoder.decode([Session].self, from: Data(json.utf8))
        XCTAssertNil(sessions[0].syncedUntil)
        XCTAssertEqual(ProjectTime.pendingWork(sessions).count, 1)
    }

    func testUneSessionIgnoreeNeRepartJamaisMemeSiElleAvance() throws {
        tracker.start(.n7, task: step)
        clock.advance(60)
        tracker.heartbeat()
        let session = try XCTUnwrap(ProjectTime.pendingWork(tracker.sessions).first)
        tracker.markSynced(sessionID: session.id, until: .distantFuture)
        clock.advance(3600)
        tracker.heartbeat()
        tracker.stop()
        XCTAssertTrue(ProjectTime.pendingWork(tracker.sessions).isEmpty)
        // La date lointaine survit à l'écriture et à la relecture du fichier.
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let reloaded = try decoder.decode([Session].self, from: encoder.encode(tracker.sessions))
        XCTAssertTrue(ProjectTime.pendingWork(reloaded).isEmpty)
    }

    func testMarquerUneSessionInconnueNeFaitRien() {
        tracker.start(.n7, task: step)
        let saves = storage.saveCount
        tracker.markSynced(sessionID: UUID(), until: clock.date)
        XCTAssertEqual(storage.saveCount, saves)
    }

    // MARK: - Ce qui est envoyé

    func testLeCorpsPorteLesIdentifiantsEtDesDatesEnUTC() throws {
        let start = Date(timeIntervalSince1970: 1_796_000_000) // 2026-11-30T00:53:20Z
        var session = Session(category: .n7, start: start, task: step)
        session.end = start.addingTimeInterval(5400)
        let (data, end) = try XCTUnwrap(try WorkSessionBuilder.body(for: session))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["project_id"] as? Int, 3)
        XCTAssertEqual(object["step_id"] as? Int, 12)
        XCTAssertEqual(object["start"] as? String, "2026-11-30T00:53:20Z")
        XCTAssertEqual(object["end"] as? String, "2026-11-30T02:23:20Z")
        XCTAssertEqual(end, session.end)
        XCTAssertEqual(object.count, 4, "rien d'autre : ni le nom de l'étape, ni la catégorie")
    }

    func testSansEtapeIlNYAPasDeCorps() throws {
        XCTAssertNil(try WorkSessionBuilder.body(for: Session(category: .n7, start: Date())))
    }
}

/// Le client : la bonne route, le bon jeton, et ce qu'on fait d'un refus.
final class ProjectWorkClientTests: XCTestCase {
    private var directory: URL!
    private var client: ProjectClient!
    private let step = TaskRef(projectID: 3, projectName: "IDM", stepID: 12, stepTitle: "Métamodèle")

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("travail-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        client = ProjectClient(environment: ["PROJECT_CONFIG_DIR": directory.path],
                               session: URLSession(configuration: configuration))
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
        StubURLProtocol.lastBody = nil
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func configure() throws {
        try "https://exemple.test/".write(to: directory.appendingPathComponent("server"), atomically: true, encoding: .utf8)
        try "jeton\n".write(to: directory.appendingPathComponent("token"), atomically: true, encoding: .utf8)
    }

    private func finishedSession() -> Session {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = Session(category: .n7, start: start, task: step)
        session.end = start.addingTimeInterval(600)
        return session
    }

    func testEnvoyerLesHeuresFaitUnPUTSurLUUIDEnMinuscules() async throws {
        try configure()
        StubURLProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        let session = finishedSession()
        let sent = try await client.sendWork(session)
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.absoluteString, "https://exemple.test/api/work-sessions/\(session.id.uuidString.lowercased())")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer jeton")
        XCTAssertEqual(sent, session.end)
        XCTAssertNotNil(StubURLProtocol.lastBody)
    }

    func testSansEtapeRienNeSort() async throws {
        try configure()
        StubURLProtocol.handler = { _ in XCTFail("aucune requête attendue"); return (200, Data()) }
        let sent = try await client.sendWork(Session(category: .n7, start: Date()))
        XCTAssertNil(sent)
    }

    func testSansConfigurationOnLeDit() async {
        do {
            _ = try await client.sendWork(finishedSession())
            XCTFail("doit échouer")
        } catch let failure as ProjectClient.Failure {
            XCTAssertEqual(failure, .notConfigured)
            XCTAssertFalse(failure.isPermanent)
        } catch { XCTFail("\(error)") }
    }

    func testSeulUnRefusDeProjectEstDefinitif() async throws {
        try configure()
        let projectError = Data(#"{"error":"Not found"}"#.utf8)
        // (code, corps, définitif ?) : un 404 sans le corps de Project n'est pas un abandon.
        let cases: [(Int, Data, Bool)] = [
            (404, projectError, true), (400, projectError, true), (422, projectError, true),
            (404, Data(), false), (404, Data("<html>not found</html>".utf8), false),
            (401, projectError, false), (500, projectError, false),
        ]
        for (code, body, permanent) in cases {
            StubURLProtocol.handler = { _ in (code, body) }
            do {
                _ = try await client.sendWork(finishedSession())
                XCTFail("\(code) doit échouer")
            } catch let failure as ProjectClient.Failure {
                XCTAssertEqual(failure.isPermanent, permanent, "code \(code), corps \(body.count) octets")
                XCTAssertEqual(failure, permanent ? .rejected(code) : .refused(code))
            }
        }
    }

    func testReseauCoupeNEstPasDefinitif() async throws {
        try configure()
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await client.sendWork(finishedSession())
            XCTFail("doit échouer")
        } catch let failure as ProjectClient.Failure {
            XCTAssertEqual(failure, .unreachable("réseau"))
            XCTAssertFalse(failure.isPermanent, "on réessaiera à la prochaine minute")
        }
    }
}
