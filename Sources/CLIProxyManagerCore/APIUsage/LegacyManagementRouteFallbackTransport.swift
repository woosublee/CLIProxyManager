import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends management requests to the v8 routes and, when the running proxy
/// predates them (CLIProxyAPI before 8.0 answers an unknown route with a plain
/// 404), retries once on the matching v0 route. A proxy started by an older app
/// build can keep running until it is restarted onto the bundled binary.
/// Upstream retires the v0 routes on 2027-01-01, after which only v8 answers.
struct LegacyManagementRouteFallbackTransport: ManagementAPIHTTPTransport {
    static let legacyPaths: [String: String] = [
        "/v8/management/observability/usage/queue": "/v0/management/usage-queue",
        "/v8/management/credentials": "/v0/management/auth-files",
        "/v8/management/routing/cooldown/reset": "/v0/management/reset-quota",
        "/v8/management/requests/api-call": "/v0/management/api-call"
    ]

    private let base: any ManagementAPIHTTPTransport

    init(base: any ManagementAPIHTTPTransport) {
        self.base = base
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await base.send(request)
        guard response.statusCode == 404,
              !Self.isHandlerError(data),
              let url = request.url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let legacyPath = Self.legacyPaths[components.path] else {
            return (data, response)
        }
        components.path = legacyPath
        guard let legacyURL = components.url else { return (data, response) }
        var legacyRequest = request
        legacyRequest.url = legacyURL
        return try await base.send(legacyRequest)
    }

    /// A handler that ran (for example reset-quota's "auth not found") answers
    /// with a JSON object carrying "error"; an unknown route does not.
    private static func isHandlerError(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        return object["error"] != nil
    }
}
