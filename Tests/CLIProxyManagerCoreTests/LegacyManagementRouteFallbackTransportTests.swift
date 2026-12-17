import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import CLIProxyManagerCore

final class LegacyManagementRouteFallbackTransportTests: XCTestCase {
    func testUnknownV8RouteRetriesOnceOnMatchingV0RouteKeepingQueryAndBody() async throws {
        for (v8Path, v0Path) in LegacyManagementRouteFallbackTransport.legacyPaths {
            let base = RecordingTransport(responses: [
                (404, "404 page not found"),
                (200, "[]")
            ])
            var request = URLRequest(url: URL(string: "http://127.0.0.1:28317\(v8Path)?count=5")!)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("Bearer key", forHTTPHeaderField: "Authorization")

            let (_, response) = try await LegacyManagementRouteFallbackTransport(base: base).send(request)

            XCTAssertEqual(response.statusCode, 200)
            XCTAssertEqual(base.requests.map { $0.url?.absoluteString }, [
                "http://127.0.0.1:28317\(v8Path)?count=5",
                "http://127.0.0.1:28317\(v0Path)?count=5"
            ])
            XCTAssertEqual(base.requests.last?.httpMethod, "POST")
            XCTAssertEqual(base.requests.last?.httpBody, Data("{}".utf8))
            XCTAssertEqual(base.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer key")
        }
    }

    func testHandlerErrorsSuccessAndUnmappedRoutesAreNotRetried() async throws {
        let cases: [(path: String, status: Int, body: String)] = [
            ("/v8/management/routing/cooldown/reset", 404, #"{"error":"auth not found"}"#),
            ("/v8/management/credentials", 200, #"{"files":[]}"#),
            ("/v8/management/credentials", 401, "{}"),
            ("/v8/management/config", 404, "404 page not found"),
            ("/v0/management/auth-files", 404, "404 page not found")
        ]
        for testCase in cases {
            let base = RecordingTransport(responses: [(testCase.status, testCase.body)])
            let request = URLRequest(url: URL(string: "http://127.0.0.1:28317\(testCase.path)")!)

            let (data, response) = try await LegacyManagementRouteFallbackTransport(base: base).send(request)

            XCTAssertEqual(response.statusCode, testCase.status, testCase.path)
            XCTAssertEqual(String(decoding: data, as: UTF8.self), testCase.body)
            XCTAssertEqual(base.requests.count, 1, "\(testCase.path) \(testCase.status) must not retry")
        }
    }
}

private final class RecordingTransport: ManagementAPIHTTPTransport, @unchecked Sendable {
    private let responses: [(Int, String)]
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []

    init(responses: [(Int, String)]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock { () -> (Int, String) in
            requests.append(request)
            return responses[min(requests.count - 1, responses.count - 1)]
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
