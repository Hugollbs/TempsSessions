import XCTest
@testable import TempsSessionsCore

/// Faux réseau : la réponse est choisie par le test, rien ne sort de la machine.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        // Le corps d'une requête POST arrive en flux dans URLProtocol : on le relit en entier.
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            Self.lastBody = data
        } else {
            Self.lastBody = request.httpBody
        }
        do {
            let (code, data) = try Self.handler!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class ProjectClientTests: XCTestCase {
    private var directory: URL!
    private var client: ProjectClient!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("projet-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        client = ProjectClient(environment: ["PROJECT_CONFIG_DIR": directory.path],
                               session: URLSession(configuration: configuration))
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
        StubURLProtocol.lastBody = nil
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func configure(server: String = "https://exemple.test/", token: String = "jeton-de-test\n") throws {
        try server.write(to: directory.appendingPathComponent("server"), atomically: true, encoding: .utf8)
        try token.write(to: directory.appendingPathComponent("token"), atomically: true, encoding: .utf8)
    }

    private let context = Data(#"{"projects":[{"id":1,"name":"Alpha","demand":2,"steps":[{"id":10,"title":"Lire"}]}]}"#.utf8)

    func testLireLesTachesEnvoieLeJetonALaBonneAdresse() async throws {
        try configure()
        StubURLProtocol.handler = { _ in (200, self.context) }
        let tasks = try await client.tasks()
        XCTAssertEqual(tasks.map(\.ref.stepTitle), ["Lire"])
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://exemple.test/api/context", "la barre finale de l'adresse est retirée")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer jeton-de-test", "le saut de ligne du fichier est retiré")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testTerminerUneEtapePosteUneProposition() async throws {
        try configure()
        StubURLProtocol.handler = { _ in (201, Data(#"{"id":5,"applied":true}"#.utf8)) }
        let task = TaskRef(projectID: 1, projectName: "Alpha", stepID: 10, stepTitle: "Lire")
        let applied = try await client.sendDone(task, spent: 3600)
        XCTAssertTrue(applied, "Project dit qu'il a coché l'étape")
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/proposals")
        let body = try XCTUnwrap(StubURLProtocol.lastBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let ops = try XCTUnwrap(json["ops"] as? [[String: Any]])
        XCTAssertEqual(ops.first?["op"] as? String, "done_step")
        XCTAssertEqual(ops.first?["step"] as? Int, 10)
        XCTAssertEqual(json["auto_apply"] as? Bool, true)
    }

    func testUneEtapeNonAppliqueeAttendDansReview() async throws {
        try configure()
        let task = TaskRef(projectID: 1, projectName: "Alpha", stepID: 10, stepTitle: "Lire")
        // Réponse sans « applied » (un ancien Project) ou avec applied=false : la proposition attend.
        for answer in [#"{"id":5}"#, #"{"id":5,"applied":false}"#] {
            StubURLProtocol.handler = { _ in (201, Data(answer.utf8)) }
            let applied = try await client.sendDone(task, spent: 60)
            XCTAssertFalse(applied, answer)
        }
    }

    func testJetonRefuseDonneUneErreurClaire() async throws {
        try configure()
        StubURLProtocol.handler = { _ in (401, Data()) }
        do {
            _ = try await client.tasks()
            XCTFail("401 doit échouer")
        } catch {
            XCTAssertEqual(error as? ProjectClient.Failure, .refused(401))
            XCTAssertEqual(error.localizedDescription, "Project refuse le jeton")
        }
    }

    func testReponseIllisibleEstSignalee() async throws {
        try configure()
        StubURLProtocol.handler = { _ in (200, Data("<html>pas du json</html>".utf8)) }
        do {
            _ = try await client.tasks()
            XCTFail("une réponse illisible doit échouer")
        } catch {
            XCTAssertEqual(error as? ProjectClient.Failure, .unreadable)
        }
    }

    func testReseauCoupeDonneInjoignable() async throws {
        try configure()
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await client.tasks()
            XCTFail("réseau coupé doit échouer")
        } catch {
            guard case .unreachable = error as? ProjectClient.Failure else { return XCTFail("attendu : injoignable, reçu \(error)") }
        }
    }

    func testSansConfigurationOnLeDit() async {
        do {
            _ = try await client.tasks()
            XCTFail("sans fichiers, doit échouer")
        } catch {
            XCTAssertEqual(error as? ProjectClient.Failure, .notConfigured)
        }
    }

    func testUneAdresseQuiNEstPasHttpEstRefusee() async throws {
        try configure(server: "file:///etc/passwd")
        do {
            _ = try await client.tasks()
            XCTFail("seules les adresses http(s) sont acceptées")
        } catch {
            XCTAssertEqual(error as? ProjectClient.Failure, .notConfigured)
        }
        XCTAssertNil(StubURLProtocol.lastRequest, "aucune requête ne doit partir")
    }
}
