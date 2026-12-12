import Foundation

/// Parle à Project (le site hébergé sur plante). Même configuration que le skill /project :
/// `~/.config/project/server` (adresse) et `~/.config/project/token`. Le jeton est relu à chaque appel,
/// jamais gardé en mémoire ni recopié ailleurs.
public struct ProjectClient {
    public enum Failure: LocalizedError, Equatable {
        case notConfigured
        case unreachable(String)
        case refused(Int)
        case unreadable

        /// Un refus que réessayer ne changera pas : le projet n'existe plus (404) ou les données sont refusées
        /// (400, 422). À la différence d'un réseau coupé ou d'un jeton refusé, on n'insiste pas.
        public var isPermanent: Bool {
            if case let .refused(code) = self { return [400, 404, 422].contains(code) }
            return false
        }

        public var errorDescription: String? {
            switch self {
            case .notConfigured: return "Project non configuré (~/.config/project)"
            case let .unreachable(reason): return "Project injoignable (\(reason))"
            case let .refused(code): return code == 401 ? "Project refuse le jeton" : "Project a répondu \(code)"
            case .unreadable: return "Réponse de Project illisible"
            }
        }
    }

    /// Assez court pour que le panneau ne reste pas bloqué, assez long pour un réseau Tailscale lent.
    private let timeout: TimeInterval = 5
    private let configDirectory: URL
    private let session: URLSession

    /// `PROJECT_CONFIG_DIR` permet d'essayer l'app contre un faux serveur, sans toucher au vrai jeton.
    /// `session` est injectable pour les tests (réponses simulées, sans réseau).
    public init(environment: [String: String] = ProcessInfo.processInfo.environment,
                session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
        if let custom = environment["PROJECT_CONFIG_DIR"], !custom.isEmpty {
            configDirectory = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            configDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config/project", isDirectory: true)
        }
    }

    /// Le prochain pas de chaque projet, du plus exigeant au moins exigeant.
    public func tasks() async throws -> [ProjectTask] {
        let data = try await send(path: "/api/context", method: "GET", body: nil)
        do { return try ProjectContext.tasks(from: data) } catch { throw Failure.unreadable }
    }

    /// Envoie « étape terminée » sous forme de proposition : Hugo la valide dans Project.
    public func sendDone(_ task: TaskRef, spent: TimeInterval) async throws {
        let body = try ProposalBuilder.doneStep(task, spent: spent)
        _ = try await send(path: "/api/proposals", method: "POST", body: body)
    }

    /// Envoie les heures d'une session à Project (`PUT /api/work-sessions/{uuid}`). Renvoie la fin envoyée, ou
    /// `nil` si la session n'a pas d'étape (rien à envoyer).
    @discardableResult
    public func sendWork(_ session: Session) async throws -> Date? {
        guard let (body, end) = try WorkSessionBuilder.body(for: session) else { return nil }
        _ = try await send(path: "/api/work-sessions/\(session.id.uuidString.lowercased())", method: "PUT", body: body)
        return end
    }

    // MARK: - Privé

    private func send(path: String, method: String, body: Data?) async throws -> Data {
        let (server, token) = try configuration()
        guard let url = URL(string: server + path) else { throw Failure.notConfigured }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("temps-sessions", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { throw Failure.refused(code) }
            return data
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.unreachable((error as? URLError)?.code == .timedOut ? "délai dépassé" : "réseau")
        }
    }

    private func configuration() throws -> (server: String, token: String) {
        func read(_ name: String) -> String? {
            let text = try? String(contentsOf: configDirectory.appendingPathComponent(name), encoding: .utf8)
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        guard var server = read("server"), let token = read("token"),
              let scheme = URL(string: server)?.scheme, ["http", "https"].contains(scheme)
        else { throw Failure.notConfigured }
        while server.hasSuffix("/") { server.removeLast() }
        return (server, token)
    }
}
