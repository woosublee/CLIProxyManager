import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct CLIProxyAPISubscriptionQuotaClient: ConcurrentSubscriptionQuotaFetching, AccountQuotaResetting {
    private let keyStore: any SubscriptionUsageManagementKeyProviding
    private let transport: any ManagementAPIHTTPTransport
    private let now: @Sendable () -> Date

    public init() {
        self.init(
            keyStore: SubscriptionUsageManagementKeyFileStore(),
            transport: URLSessionManagementAPIHTTPTransport(),
            now: { Date() }
        )
    }

    init(
        keyStore: any SubscriptionUsageManagementKeyProviding,
        transport: any ManagementAPIHTTPTransport,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.keyStore = keyStore
        self.transport = LegacyManagementRouteFallbackTransport(base: transport)
        self.now = now
    }

    public func fetchUsage(port: Int, profiles: [AuthProfile]) async -> SubscriptionUsageReport {
        await fetchUsage(port: port, profiles: profiles, resetCreditsProfileIDs: [])
    }

    public func fetchUsage(
        port: Int,
        profiles: [AuthProfile],
        resetCreditsProfileIDs: Set<String>
    ) async -> SubscriptionUsageReport {
        await fetchUsage(
            port: port,
            profiles: profiles,
            usageProfileIDs: Set(profiles.map(\.id)),
            resetCreditsProfileIDs: resetCreditsProfileIDs
        )
    }

    public func fetchUsage(
        port: Int,
        profiles: [AuthProfile],
        usageProfileIDs: Set<String>,
        resetCreditsProfileIDs: Set<String>
    ) async -> SubscriptionUsageReport {
        let fetchedAt = now()
        let usageProfiles = profiles.filter { usageProfileIDs.contains($0.id) }
        let resetCreditsProfiles = profiles.filter {
            $0.type == .codex && resetCreditsProfileIDs.contains($0.id)
        }
        guard (1...65_535).contains(port) else {
            return report(
                for: usageProfiles,
                state: .unavailable(.proxyUnavailable),
                resetCreditsProfiles: resetCreditsProfiles,
                resetCreditsIssue: .transientFailure,
                fetchedAt: fetchedAt
            )
        }
        guard keyStore.isConfigured(), let managementKey = try? keyStore.managementKey() else {
            return report(
                for: usageProfiles,
                state: .managementKeyNotConfigured,
                resetCreditsProfiles: resetCreditsProfiles,
                resetCreditsIssue: .transientFailure,
                fetchedAt: fetchedAt
            )
        }

        let baseURL = URL(string: "http://127.0.0.1:\(port)/v8/management")!
        let authFilesResponse: (data: Data, statusCode: Int)
        do {
            authFilesResponse = try await sendManagementRequest(
                url: baseURL.appendingPathComponent("credentials"),
                method: "GET",
                managementKey: managementKey,
                body: nil
            )
        } catch {
            return report(
                for: usageProfiles,
                state: .unavailable(.proxyUnavailable),
                resetCreditsProfiles: resetCreditsProfiles,
                resetCreditsIssue: .transientFailure,
                fetchedAt: fetchedAt
            )
        }
        guard (200..<300).contains(authFilesResponse.statusCode) else {
            return report(
                for: usageProfiles,
                state: .unavailable(issue(forManagementStatus: authFilesResponse.statusCode)),
                resetCreditsProfiles: resetCreditsProfiles,
                resetCreditsIssue: resetCreditsPreflightIssue(for: authFilesResponse.statusCode),
                fetchedAt: fetchedAt
            )
        }

        let credentialRecords: [ManagedCredential]
        do {
            credentialRecords = try decodeCredentialRecords(authFilesResponse.data)
        } catch {
            return report(
                for: usageProfiles,
                state: .unavailable(.schemaMismatch),
                resetCreditsProfiles: resetCreditsProfiles,
                resetCreditsIssue: .schemaMismatch,
                fetchedAt: fetchedAt
            )
        }

        var states: [String: AccountSubscriptionUsageState] = [:]
        var resetCreditOutcomes: [String: CodexResetCreditsRefreshOutcome] = [:]
        var resetCreditsAttemptedProfileIDs: Set<String> = []
        var resetCreditsDeferredProfileIDs: Set<String> = []
        for profile in profiles {
            let requestsUsage = usageProfileIDs.contains(profile.id)
            let requestsResetCredits = profile.type == .codex
                && resetCreditsProfileIDs.contains(profile.id)
            guard requestsUsage || requestsResetCredits else { continue }

            if profile.disabled {
                if requestsUsage {
                    states[profile.id] = .unavailable(.credentialDisabled)
                }
                if requestsResetCredits {
                    resetCreditOutcomes[profile.id] = .unavailable(.credentialRejected)
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
                continue
            }
            guard let credential = credentialRecords.first(where: {
                $0.name == profile.fileName && $0.provider == profile.type.rawValue
            }) else {
                if requestsUsage {
                    states[profile.id] = .unavailable(.authFileNotMatched)
                }
                if requestsResetCredits {
                    resetCreditOutcomes[profile.id] = .unavailable(.credentialRejected)
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
                continue
            }
            if credential.disabled || credential.status == "disabled" {
                if requestsUsage {
                    states[profile.id] = .unavailable(.credentialDisabled)
                }
                if requestsResetCredits {
                    resetCreditOutcomes[profile.id] = .unavailable(.credentialRejected)
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
                continue
            }
            if credential.status == "expired" {
                if requestsUsage {
                    states[profile.id] = .unavailable(.credentialExpired)
                }
                if requestsResetCredits {
                    resetCreditOutcomes[profile.id] = .unavailable(.credentialRejected)
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
                continue
            }
            guard !credential.authIndex.isEmpty else {
                if requestsUsage {
                    states[profile.id] = .unavailable(.authFileNotMatched)
                }
                if requestsResetCredits {
                    resetCreditOutcomes[profile.id] = .unavailable(.credentialRejected)
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
                continue
            }

            if requestsUsage {
                states[profile.id] = await fetchUsage(
                    for: profile,
                    credential: credential,
                    managementBaseURL: baseURL,
                    managementKey: managementKey,
                    fetchedAt: fetchedAt
                )
            }

            if requestsResetCredits {
                let result = await fetchResetCredits(
                    for: profile,
                    credential: credential,
                    managementBaseURL: baseURL,
                    managementKey: managementKey,
                    fetchedAt: fetchedAt
                )
                resetCreditOutcomes[profile.id] = result.outcome
                switch result.disposition {
                case .attempted:
                    resetCreditsAttemptedProfileIDs.insert(profile.id)
                case .deferred:
                    resetCreditsDeferredProfileIDs.insert(profile.id)
                }
            }
        }

        return SubscriptionUsageReport(
            statesByProfileID: states,
            cooldownStatesByProfileID: decodeCooldownStates(authFilesResponse.data, profiles: usageProfiles, fetchedAt: fetchedAt),
            resetCreditsOutcomesByProfileID: resetCreditOutcomes,
            resetCreditsAttemptedProfileIDs: resetCreditsAttemptedProfileIDs,
            resetCreditsDeferredProfileIDs: resetCreditsDeferredProfileIDs,
            fetchedAt: fetchedAt
        )
    }

    public func resetQuota(
        port: Int,
        profile: AuthProfile,
        authorize: @escaping @Sendable () async -> Bool
    ) async throws -> AccountQuotaResetResult {
        guard (1...65_535).contains(port) else { throw AccountQuotaResetError.invalidPort }
        guard !profile.disabled else { throw AccountQuotaResetError.management(.credentialDisabled) }
        guard keyStore.isConfigured(), let key = try? keyStore.managementKey(),
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AccountQuotaResetError.managementKeyNotConfigured
        }
        try Task.checkCancellation()
        guard await authorize() else { throw CancellationError() }
        let baseURL = URL(string: "http://127.0.0.1:\(port)/v8/management")!
        do {
            let response = try await sendManagementRequest(
                url: baseURL.appendingPathComponent("credentials"), method: "GET", managementKey: key, body: nil
            )
            guard (200..<300).contains(response.statusCode) else {
                throw AccountQuotaResetError.management(issue(forManagementStatus: response.statusCode))
            }
            let matches = try decodeCredentialRecords(response.data).filter {
                $0.name == profile.fileName && $0.provider == profile.type.rawValue
            }
            guard matches.count == 1, let credential = matches.first,
                  !credential.authIndex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AccountQuotaResetError.management(.authFileNotMatched)
            }
            guard !credential.disabled, credential.status != "disabled" else {
                throw AccountQuotaResetError.management(.credentialDisabled)
            }
            guard credential.status != "expired" else { throw AccountQuotaResetError.management(.credentialExpired) }
            let state = decodeCooldownStates(response.data, profiles: [profile], fetchedAt: now())[profile.id]
                ?? .unavailable(.schemaMismatch)
            switch state {
            case .unavailable(let issue): throw AccountQuotaResetError.management(issue)
            case .observed(let snapshot) where !snapshot.cooldowns.contains(where: \.isQuota): return .notNeeded(state)
            case .observed, .unsupported: break
            }
            try Task.checkCancellation()
            guard await authorize() else { throw CancellationError() }
            try Task.checkCancellation()
            let result = try await sendManagementRequest(
                url: baseURL.appendingPathComponent("routing/cooldown/reset"), method: "POST", managementKey: key,
                body: JSONSerialization.data(withJSONObject: ["auth_index": credential.authIndex])
            )
            guard (200..<300).contains(result.statusCode) else {
                if result.statusCode == 404,
                   let body = (try? JSONSerialization.jsonObject(with: result.data)) as? [String: Any],
                   body["error"] as? String == "auth not found" {
                    throw AccountQuotaResetError.management(.authFileNotMatched)
                }
                throw AccountQuotaResetError.management(issue(forManagementStatus: result.statusCode))
            }
            guard let acknowledgment = (try? JSONSerialization.jsonObject(with: result.data)) as? [String: Any],
                  acknowledgment["status"] as? String == "ok",
                  acknowledgment["auth_index"] as? String == credential.authIndex else {
                throw AccountQuotaResetError.management(.schemaMismatch)
            }
            return .reset
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AccountQuotaResetError {
            throw error
        } catch is DecodingError {
            throw AccountQuotaResetError.management(.schemaMismatch)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw AccountQuotaResetError.management(.proxyUnavailable)
        }
    }

    private func decodeCooldownStates(
        _ data: Data, profiles: [AuthProfile], fetchedAt: Date
    ) -> [String: AccountCooldownState] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = object["files"] as? [[String: Any]] else {
            return Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, .unavailable(.schemaMismatch)) })
        }
        return Dictionary(uniqueKeysWithValues: profiles.map { profile in
            let matches = files.filter {
                $0["name"] as? String == profile.fileName
                    && ($0["provider"] as? String)?.lowercased() == profile.type.rawValue
            }
            guard matches.count == 1, let file = matches.first else {
                return (profile.id, .unavailable(.authFileNotMatched))
            }
            guard let value = file["cooldowns"], !(value is NSNull) else { return (profile.id, .unsupported) }
            do {
                guard let entries = value as? [[String: Any]] else {
                    return (profile.id, .unavailable(.schemaMismatch))
                }
                let cooldowns = try entries.map { entry -> AccountCooldown in
                    guard let scope = entry["scope"] as? String, !scope.isEmpty,
                          let reason = entry["reason"] as? String, !reason.isEmpty,
                          let retryString = entry["retry_at"] as? String,
                          let retryAt = try resetDate(retryString),
                          let number = entry["remaining_seconds"] as? NSNumber,
                          CFGetTypeID(number) != CFBooleanGetTypeID(),
                          let remaining = entry["remaining_seconds"] as? Int, remaining >= 0 else {
                        throw AccountQuotaResetError.management(.schemaMismatch)
                    }
                    return AccountCooldown(scope: scope, modelKey: entry["model_key"] as? String,
                                           reason: reason, retryAt: retryAt, remainingSeconds: remaining)
                }
                let observedAt = try resetDate(object["observed_at"]) ?? fetchedAt
                return (profile.id, .observed(.init(cooldowns: cooldowns, observedAt: observedAt)))
            } catch {
                return (profile.id, .unavailable(.schemaMismatch))
            }
        })
    }

    private func fetchUsage(
        for profile: AuthProfile,
        credential: ManagedCredential,
        managementBaseURL: URL,
        managementKey: String,
        fetchedAt: Date
    ) async -> AccountSubscriptionUsageState {
        let requestBody: Data
        do {
            requestBody = try apiCallRequest(for: profile.type, authIndex: credential.authIndex)
        } catch {
            return .unavailable(.providerContractUnsupported)
        }

        do {
            let response = try await sendManagementRequest(
                url: managementBaseURL.appendingPathComponent("requests/api-call"),
                method: "POST",
                managementKey: managementKey,
                body: requestBody
            )
            guard (200..<300).contains(response.statusCode) else {
                return .unavailable(issue(forManagementStatus: response.statusCode))
            }
            let apiResponse: APICallResponse
            do {
                apiResponse = try decodeAPICallResponse(response.data)
            } catch {
                return .unavailable(.schemaMismatch)
            }
            if apiResponse.statusCode == 401 || apiResponse.statusCode == 403 {
                return .unavailable(.credentialExpired)
            }
            if apiResponse.statusCode == 404 || apiResponse.statusCode == 405 || apiResponse.statusCode == 501 {
                return .unavailable(.providerContractUnsupported)
            }
            if apiResponse.statusCode == 429 || apiResponse.statusCode >= 500 {
                return .unavailable(.transientFailure)
            }
            guard (200..<300).contains(apiResponse.statusCode) else {
                return .unavailable(.transientFailure)
            }

            do {
                let windows = try decodeWindows(from: apiResponse.body, provider: profile.type)
                return .available(SubscriptionUsageSnapshot(
                    profileID: profile.id,
                    provider: profile.type,
                    windows: windows,
                    fetchedAt: fetchedAt
                ))
            } catch {
                return .unavailable(.schemaMismatch)
            }
        } catch {
            return .unavailable(.transientFailure)
        }
    }

    private enum ResetCreditsDisposition {
        case attempted
        case deferred
    }

    private struct ResetCreditsResult {
        let outcome: CodexResetCreditsRefreshOutcome
        let disposition: ResetCreditsDisposition
    }

    private func fetchResetCredits(
        for profile: AuthProfile,
        credential: ManagedCredential,
        managementBaseURL: URL,
        managementKey: String,
        fetchedAt: Date
    ) async -> ResetCreditsResult {
        guard let accountID = profile.accountID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !accountID.isEmpty else {
            return ResetCreditsResult(
                outcome: .unavailable(.accountIDUnavailable),
                disposition: .deferred
            )
        }

        let requestBody: Data
        do {
            requestBody = try JSONSerialization.data(withJSONObject: [
                "auth_index": credential.authIndex,
                "method": "GET",
                "url": "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits",
                "header": [
                    "Authorization": "Bearer $TOKEN$",
                    "ChatGPT-Account-ID": accountID,
                    "originator": "Codex Desktop",
                    "Accept": "application/json"
                ]
            ], options: [.sortedKeys])
        } catch {
            return ResetCreditsResult(
                outcome: .unavailable(.schemaMismatch),
                disposition: .deferred
            )
        }

        let outcome: CodexResetCreditsRefreshOutcome
        do {
            let response = try await sendManagementRequest(
                url: managementBaseURL.appendingPathComponent("requests/api-call"),
                method: "POST",
                managementKey: managementKey,
                body: requestBody
            )
            guard (200..<300).contains(response.statusCode) else {
                return ResetCreditsResult(
                    outcome: .unavailable(resetCreditsIssue(for: response.statusCode)),
                    disposition: .attempted
                )
            }

            let apiResponse: APICallResponse
            do {
                apiResponse = try decodeAPICallResponse(response.data)
            } catch {
                return ResetCreditsResult(
                    outcome: .unavailable(.schemaMismatch),
                    disposition: .attempted
                )
            }
            guard (200..<300).contains(apiResponse.statusCode) else {
                return ResetCreditsResult(
                    outcome: .unavailable(resetCreditsIssue(for: apiResponse.statusCode)),
                    disposition: .attempted
                )
            }

            do {
                outcome = .available(try decodeResetCredits(
                    apiResponse.body,
                    profileID: profile.id,
                    fetchedAt: fetchedAt
                ))
            } catch {
                outcome = .unavailable(.schemaMismatch)
            }
        } catch {
            outcome = .unavailable(.transientFailure)
        }
        return ResetCreditsResult(outcome: outcome, disposition: .attempted)
    }

    private func resetCreditsIssue(for statusCode: Int) -> CodexResetCreditsIssue {
        switch statusCode {
        case 401, 403: .credentialRejected
        case 404, 405, 501: .endpointUnsupported
        case 429, 500...599: .transientFailure
        default: .transientFailure
        }
    }

    private func resetCreditsPreflightIssue(for statusCode: Int) -> CodexResetCreditsIssue {
        switch statusCode {
        case 404, 405, 501: .endpointUnsupported
        default: .transientFailure
        }
    }

    private func report(
        for profiles: [AuthProfile],
        state: AccountSubscriptionUsageState,
        resetCreditsProfiles: [AuthProfile] = [],
        resetCreditsIssue: CodexResetCreditsIssue? = nil,
        fetchedAt: Date
    ) -> SubscriptionUsageReport {
        let resetCreditsOutcomes: [String: CodexResetCreditsRefreshOutcome]
        if let resetCreditsIssue {
            resetCreditsOutcomes = Dictionary(uniqueKeysWithValues: resetCreditsProfiles.map {
                ($0.id, .unavailable(resetCreditsIssue))
            })
        } else {
            resetCreditsOutcomes = [:]
        }
        return SubscriptionUsageReport(
            statesByProfileID: Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, state) }),
            cooldownStatesByProfileID: Dictionary(uniqueKeysWithValues: profiles.map {
                ($0.id, .unavailable(state.issue ?? .proxyUnavailable))
            }),
            resetCreditsOutcomesByProfileID: resetCreditsOutcomes,
            fetchedAt: fetchedAt
        )
    }

    private func sendManagementRequest(
        url: URL,
        method: String,
        managementKey: String,
        body: Data?
    ) async throws -> (data: Data, statusCode: Int) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(managementKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await transport.send(request)
        return (data, response.statusCode)
    }

    private func apiCallRequest(for provider: AuthProfileType, authIndex: String) throws -> Data {
        let details: (url: String, method: String, header: [String: String])
        switch provider {
        case .claude:
            details = (
                "https://api.anthropic.com/api/oauth/usage",
                "GET",
                [
                    "Authorization": "Bearer $TOKEN$",
                    "Accept": "application/json",
                    "anthropic-version": "2023-06-01",
                    "anthropic-beta": "oauth-2025-04-20",
                    "User-Agent": "claude-code/1.0"
                ]
            )
        case .codex:
            details = (
                "https://chatgpt.com/backend-api/wham/usage",
                "GET",
                [
                    "Authorization": "Bearer $TOKEN$",
                    "Accept": "application/json",
                    "User-Agent": "codex-cli/1.0"
                ]
            )
        }
        return try JSONSerialization.data(withJSONObject: [
            "auth_index": authIndex,
            "method": details.method,
            "url": details.url,
            "header": details.header
        ], options: [.sortedKeys])
    }

    private func decodeCredentialRecords(_ data: Data) throws -> [ManagedCredential] {
        try JSONDecoder().decode(AuthFilesResponse.self, from: data).files.map(ManagedCredential.init)
    }

    private func decodeAPICallResponse(_ data: Data) throws -> APICallResponse {
        let response = try JSONDecoder().decode(APICallResponsePayload.self, from: data)
        guard let bodyData = response.body.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid body"))
        }
        return APICallResponse(statusCode: response.statusCode, body: bodyData)
    }

    private func decodeWindows(from data: Data, provider: AuthProfileType) throws -> [UsageWindow] {
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let object else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid quota object")) }
        switch provider {
        case .claude:
            return try decodeClaudeWindows(object)
        case .codex:
            return try decodeCodexWindows(object)
        }
    }

    private func decodeClaudeWindows(_ object: [String: Any]) throws -> [UsageWindow] {
        let specs: [(String, String)] = [
            ("five_hour", "5h"),
            ("seven_day", "7d"),
            ("seven_day_sonnet", "7d Sonnet"),
            ("seven_day_opus", "7d Opus"),
            ("extra_usage", "Extra usage")
        ]
        let windows = try specs.compactMap { key, label -> UsageWindow? in
            guard let raw = object[key] as? [String: Any] else { return nil }
            if key == "extra_usage" {
                if let enabled = raw["is_enabled"] as? Bool, !enabled { return nil }
                guard let utilization = number(raw["utilization"]), (0...100).contains(utilization) else {
                    return nil
                }
                return UsageWindow(id: key, label: label, usedPercent: utilization, resetAt: try resetDate(raw["resets_at"]))
            }
            guard let utilization = number(raw["utilization"]), (0...100).contains(utilization) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid utilization"))
            }
            return UsageWindow(id: key, label: label, usedPercent: utilization, resetAt: try resetDate(raw["resets_at"]))
        }
        guard !windows.isEmpty else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No Claude windows")) }
        return windows
    }

    private func decodeCodexWindows(_ object: [String: Any]) throws -> [UsageWindow] {
        guard let rateLimit = object["rate_limit"] as? [String: Any] else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing rate limit"))
        }
        let specs: [(String, String, String)] = [
            ("primary_window", "Primary", "primary"),
            ("secondary_window", "Secondary", "secondary")
        ]
        let windows = try specs.compactMap { key, label, id -> UsageWindow? in
            guard let raw = rateLimit[key] as? [String: Any] else { return nil }
            guard let usage = number(raw["used_percent"]), (0...100).contains(usage) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid Codex usage"))
            }
            return UsageWindow(
                id: id,
                label: label,
                usedPercent: usage,
                resetAt: try resetDate(raw["reset_at"]),
                limitWindowSeconds: number(raw["limit_window_seconds"])
            )
        }
        guard !windows.isEmpty else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No Codex windows")) }
        return windows
    }

    private func decodeResetCredits(
        _ data: Data,
        profileID: String,
        fetchedAt: Date
    ) throws -> CodexResetCreditsSnapshot {
        let payload = try JSONDecoder().decode(CodexResetCreditsPayload.self, from: data)
        guard payload.availableCount != nil || payload.totalEarnedCount != nil || payload.credits != nil else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: [],
                debugDescription: "Missing reset-credit fields"
            ))
        }
        let credits = try (payload.credits ?? []).map { credit in
            CodexResetCredit(
                title: credit.title,
                status: credit.status,
                resetType: credit.resetType,
                expiresAt: try resetDate(credit.expiresAt),
                grantedAt: try resetDate(credit.grantedAt)
            )
        }
        return CodexResetCreditsSnapshot(
            profileID: profileID,
            reportedAvailableCount: payload.availableCount,
            reportedTotalEarnedCount: payload.totalEarnedCount,
            credits: credits,
            fetchedAt: fetchedAt
        )
    }

    private func resetDate(_ value: Any?) throws -> Date? {
        guard let value, !(value is NSNull) else { return nil }
        if let seconds = number(value) {
            return Date(timeIntervalSince1970: seconds)
        }
        if let string = value as? String {
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: string) {
                return date
            }
            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let date = fractionalFormatter.date(from: string) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid reset date"))
            }
            return date
        }
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid reset type"))
    }

    private func number(_ value: Any?) -> Double? {
        switch value {
        case let value as Double: value
        case let value as Int: Double(value)
        case let value as NSNumber: value.doubleValue
        default: nil
        }
    }

    private func issue(forManagementStatus statusCode: Int) -> SubscriptionUsageIssue {
        switch statusCode {
        case 401, 403: .managementKeyRejected
        case 404, 405, 501: .managementAPINotSupported
        case 429, 500...599: .transientFailure
        default: .proxyUnavailable
        }
    }

}

private struct AuthFilesResponse: Decodable {
    let files: [AuthFileRecord]
}

private struct AuthFileRecord: Decodable {
    let name: String
    let provider: String
    let authIndex: String
    let status: String?
    let disabled: Bool

    enum CodingKeys: String, CodingKey {
        case name, provider, status, disabled
        case authIndex = "auth_index"
    }
}

private struct ManagedCredential {
    let name: String
    let provider: String
    let authIndex: String
    let status: String
    let disabled: Bool

    init(_ record: AuthFileRecord) {
        name = record.name
        provider = record.provider.lowercased()
        authIndex = record.authIndex
        status = record.status?.lowercased() ?? "ready"
        disabled = record.disabled
    }
}

private struct CodexResetCreditsPayload: Decodable {
    let availableCount: Int?
    let totalEarnedCount: Int?
    let credits: [CodexResetCreditPayload]?

    enum CodingKeys: String, CodingKey {
        case availableCount = "available_count"
        case totalEarnedCount = "total_earned_count"
        case credits
    }
}

private struct CodexResetCreditPayload: Decodable {
    let title: String?
    let status: String?
    let resetType: String?
    let expiresAt: String?
    let grantedAt: String?

    enum CodingKeys: String, CodingKey {
        case title, status
        case resetType = "reset_type"
        case expiresAt = "expires_at"
        case grantedAt = "granted_at"
    }
}

private struct APICallResponsePayload: Decodable {
    let statusCode: Int
    let body: String

    enum CodingKeys: String, CodingKey {
        case statusCode = "status_code"
        case body
    }
}

private struct APICallResponse {
    let statusCode: Int
    let body: Data
}
