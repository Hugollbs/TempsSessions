import XCTest
@testable import TempsSessionsCore

final class ProjectTasksTests: XCTestCase {
    /// Réponse de Project réduite à l'essentiel (noms inventés).
    private func context(_ projects: String) -> Data {
        Data(#"{"today":"2026-12-11","projects":[\#(projects)],"notebook":""}"#.utf8)
    }

    private func project(id: Int, name: String, demand: Double?, steps: [(Int, String)], color: String? = nil) -> String {
        let demandField = (demand.map { #""demand":\#($0),"# } ?? "") + (color.map { #""color":"\#($0)","# } ?? "")
        let list = steps.map { #"{"id":\#($0.0),"title":"\#($0.1)","note":""}"# }.joined(separator: ",")
        return #"{"id":\#(id),"name":"\#(name)",\#(demandField)"steps":[\#(list)],"autre":1}"#
    }

    func testPrendLePremierPasDeChaqueProjetEtClasseParDemande() throws {
        let data = context([
            project(id: 1, name: "Alpha", demand: 1.5, steps: [(10, "Lire le sujet"), (11, "Rédiger")]),
            project(id: 2, name: "Beta", demand: 3.2, steps: [(20, "Faire le TP")]),
        ].joined(separator: ","))
        let tasks = try ProjectContext.tasks(from: data)
        XCTAssertEqual(tasks.map(\.ref.stepTitle), ["Faire le TP", "Lire le sujet"])
        XCTAssertEqual(tasks.first?.ref, TaskRef(projectID: 2, projectName: "Beta", stepID: 20, stepTitle: "Faire le TP"))
        XCTAssertEqual(tasks.first?.demand, 3.2)
    }

    func testUnProjetSansEtapeEstIgnore() throws {
        let data = context([
            project(id: 1, name: "Vide", demand: 9, steps: []),
            project(id: 2, name: "Plein", demand: 1, steps: [(5, "Étape")]),
        ].joined(separator: ","))
        XCTAssertEqual(try ProjectContext.tasks(from: data).map(\.ref.projectName), ["Plein"])
    }

    func testDemandeAbsenteVautZeroEtVaApresLesAutres() throws {
        let data = context([
            project(id: 1, name: "Sans", demand: nil, steps: [(1, "a")]),
            project(id: 2, name: "Avec", demand: 0.5, steps: [(2, "b")]),
        ].joined(separator: ","))
        let tasks = try ProjectContext.tasks(from: data)
        XCTAssertEqual(tasks.map(\.ref.projectName), ["Avec", "Sans"])
        XCTAssertEqual(tasks.last?.demand, 0)
    }

    func testAEgaliteDeDemandeLOrdreEstAlphabetique() throws {
        let data = context([
            project(id: 1, name: "zebre", demand: 1, steps: [(1, "a")]),
            project(id: 2, name: "Abeille", demand: 1, steps: [(2, "b")]),
        ].joined(separator: ","))
        XCTAssertEqual(try ProjectContext.tasks(from: data).map(\.ref.projectName), ["Abeille", "zebre"])
    }

    func testLaCouleurDuProjetEstLue() throws {
        let data = context([
            project(id: 1, name: "Rose", demand: 2, steps: [(1, "a")], color: "#eb6f92"),
            project(id: 2, name: "Sans", demand: 1, steps: [(2, "b")]),
            project(id: 3, name: "Cassee", demand: 0.5, steps: [(3, "c")], color: "rouge"),
        ].joined(separator: ","))
        XCTAssertEqual(try ProjectContext.tasks(from: data).map(\.colorHex), [0xEB6F92, nil, nil])
    }

    func testTousLesProjetsSontProposesParDefaut() throws {
        let many = (1...12).map { project(id: $0, name: "P\($0)", demand: Double($0), steps: [($0 * 10, "s")]) }
        let data = context(many.joined(separator: ","))
        XCTAssertEqual(try ProjectContext.tasks(from: data).count, 12)
        XCTAssertEqual(try ProjectContext.tasks(from: data).first?.ref.projectName, "P12")
        XCTAssertEqual(try ProjectContext.tasks(from: data, limit: 3).map(\.ref.projectName), ["P12", "P11", "P10"])
        XCTAssertEqual(try ProjectContext.tasks(from: data, limit: 0).count, 0)
    }

    func testAucunProjetDonneUneListeVide() throws {
        XCTAssertEqual(try ProjectContext.tasks(from: context("")), [])
    }

    func testReponseInvalideLeveUneErreur() {
        XCTAssertThrowsError(try ProjectContext.tasks(from: Data("pas du json".utf8)))
        XCTAssertThrowsError(try ProjectContext.tasks(from: Data(#"{"autre":1}"#.utf8)))
    }

    // MARK: - Temps par étape

    func testTempsParEtapeCumuleLesSessionsDUneMemeEtape() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let task = TaskRef(projectID: 1, projectName: "P", stepID: 7, stepTitle: "S")
        let other = TaskRef(projectID: 1, projectName: "P", stepID: 8, stepTitle: "T")
        let sessions = [
            Session(category: .project, start: start, end: start.addingTimeInterval(600), task: task),
            Session(category: .project, start: start.addingTimeInterval(1000), end: start.addingTimeInterval(1300), task: task),
            Session(category: .project, start: start.addingTimeInterval(2000), end: start.addingTimeInterval(2060), task: other),
            Session(category: .n7, start: start, end: start.addingTimeInterval(9999)),
        ]
        let totals = ProjectTime.perStep(sessions, now: start.addingTimeInterval(5000))
        XCTAssertEqual(totals[7], 900)
        XCTAssertEqual(totals[8], 60)
        XCTAssertEqual(totals.count, 2, "une session sans tâche ne compte pour aucune étape")
    }

    func testUneSessionEnCoursCompteJusquaMaintenant() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let task = TaskRef(projectID: 1, projectName: "P", stepID: 7, stepTitle: "S")
        let running = Session(category: .project, start: start, task: task)
        XCTAssertEqual(ProjectTime.perStep([running], now: start.addingTimeInterval(120))[7], 120)
    }

    func testLaDerniereReponseLEmporte() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let task = TaskRef(projectID: 1, projectName: "P", stepID: 7, stepTitle: "S")
        var first = Session(category: .project, start: start, end: start.addingTimeInterval(60), task: task)
        first.outcome = .toResume
        var second = Session(category: .project, start: start.addingTimeInterval(100), end: start.addingTimeInterval(160), task: task)
        second.outcome = .done
        let unanswered = Session(category: .project, start: start.addingTimeInterval(200), end: start.addingTimeInterval(260), task: task)
        XCTAssertEqual(ProjectTime.lastOutcome(forStep: 7, in: [first, second, unanswered]), .done)
        XCTAssertNil(ProjectTime.lastOutcome(forStep: 99, in: [first, second]))
    }

    // MARK: - Envois à refaire

    func testSeulsLesTerminesNonEnvoyesSontARenvoyer() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func session(_ step: Int, at offset: TimeInterval, _ outcome: SessionOutcome?, reported: Bool? = nil) -> Session {
            let task = TaskRef(projectID: 1, projectName: "P", stepID: step, stepTitle: "S\(step)")
            var s = Session(category: .project, start: start.addingTimeInterval(offset),
                            end: start.addingTimeInterval(offset + 60), task: task)
            s.outcome = outcome
            s.reportedToProject = reported
            return s
        }
        let sessions = [
            session(1, at: 0, .done),                    // à renvoyer
            session(2, at: 100, .done, reported: true),  // déjà parti
            session(3, at: 200, .toResume),              // pas fini
            session(4, at: 300, .done),                  // terminé puis rouvert : plus rien à envoyer
            session(4, at: 400, .toResume),
            session(5, at: 500, nil),                    // pas de réponse
            session(6, at: 600, .done),
            session(6, at: 700, nil),                    // une session sans réponse ne rouvre pas l'étape
        ]
        XCTAssertEqual(ProjectTime.pendingReports(sessions).compactMap { $0.task?.stepID }, [1, 6])
    }

    // MARK: - Proposition envoyée à Project

    func testLaPropositionTermineLaBonneEtape() throws {
        let task = TaskRef(projectID: 3, projectName: "Alpha", stepID: 42, stepTitle: "Rendre le TP")
        let data = try ProposalBuilder.doneStep(task, spent: 4_800)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["title"] as? String, "Alpha : étape terminée")
        XCTAssertTrue((json["summary"] as? String ?? "").contains("1 h 20"))
        let ops = try XCTUnwrap(json["ops"] as? [[String: Any]])
        XCTAssertEqual(ops.count, 1)
        XCTAssertEqual(ops.first?["op"] as? String, "done_step")
        XCTAssertEqual(ops.first?["step"] as? Int, 42, "Project attend l'identifiant en nombre, pas en texte")
        XCTAssertEqual(json["auto_apply"] as? Bool, true, "sans cela l'étape attendrait dans Review")
    }
}
