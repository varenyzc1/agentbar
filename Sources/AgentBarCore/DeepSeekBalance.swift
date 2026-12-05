import Foundation

public struct DeepSeekBalanceSnapshot: Codable, Equatable, Sendable {
    public let currency: String
    public let total: Decimal
    public let granted: Decimal
    public let toppedUp: Decimal
    public let isAvailable: Bool
    public let fetchedAt: Date

    public init(currency: String, total: Decimal, granted: Decimal, toppedUp: Decimal, isAvailable: Bool, fetchedAt: Date) {
        self.currency = currency
        self.total = total
        self.granted = granted
        self.toppedUp = toppedUp
        self.isAvailable = isAvailable
        self.fetchedAt = fetchedAt
    }
}

public enum DeepSeekBalanceParser {
    public static func parse(_ data: Data, fetchedAt: Date = Date()) throws -> DeepSeekBalanceSnapshot {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let infos = object["balance_infos"] as? [[String: Any]],
              let info = infos.first(where: { ($0["currency"] as? String) == "CNY" }) ?? infos.first,
              let currency = info["currency"] as? String,
              let total = decimal(info["total_balance"]),
              let granted = decimal(info["granted_balance"]),
              let toppedUp = decimal(info["topped_up_balance"]) else {
            throw DeepSeekBalanceError.invalidResponse
        }
        return DeepSeekBalanceSnapshot(
            currency: currency,
            total: total,
            granted: granted,
            toppedUp: toppedUp,
            isAvailable: object["is_available"] as? Bool ?? false,
            fetchedAt: fetchedAt
        )
    }

    private static func decimal(_ value: Any?) -> Decimal? {
        guard let text = value as? String else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}

public enum DeepSeekBalanceError: LocalizedError, Equatable {
    case notConfigured
    case invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "DeepSeek API key is not configured."
        case .invalidResponse: return "Invalid DeepSeek balance response."
        case let .httpStatus(status): return "DeepSeek balance request failed (HTTP \(status))."
        }
    }
}

public struct DeepSeekAPIKeyLoader: Sendable {
    private let environment: [String: String]
    private let homeDirectory: URL

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
    }

    public func load() -> String? {
        if let key = clean(environment["DEEPSEEK_API_KEY"]) { return key }
        if let key = environmentValue(named: "DEEPSEEK_API_KEY", at: homeDirectory.appendingPathComponent(".dsh/.env")) {
            return key
        }
        let credentialFiles = [
            homeDirectory.appendingPathComponent(".dsh/.credentials.yaml"),
            homeDirectory.appendingPathComponent("Library/Application Support/dsh-desktop/harness/.credentials.yaml")
        ]
        for file in credentialFiles {
            if let key = credentialReference("DEEPSEEK_API_KEY", in: file) { return key }
        }
        return nil
    }

    private func environmentValue(named name: String, at file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("#") else { continue }
            let parts = trimmed.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            return clean(unquoted(parts[1]))
        }
        return nil
    }

    /// Reads one `refs` entry from a DeepSeek Harness credentials file. Other records are ignored.
    private func credentialReference(_ name: String, in file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        var inRefs = false
        for line in text.split(whereSeparator: \.isNewline) {
            let raw = String(line)
            if !raw.hasPrefix(" "), !raw.hasPrefix("\t") {
                inRefs = raw.trimmingCharacters(in: .whitespaces) == "refs:"
                continue
            }
            guard inRefs else { continue }
            let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name else { continue }
            let value = clean(unquoted(parts[1]))
            guard let value, value.hasPrefix("sk-") else { return nil }
            return value
        }
        return nil
    }

    private func unquoted(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return trimmed }
        let quote = trimmed.first
        if (quote == "\"" || quote == "'"), trimmed.last == quote {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

public protocol DeepSeekBalanceTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionDeepSeekBalanceTransport: DeepSeekBalanceTransport {
    public init() {}

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw DeepSeekBalanceError.invalidResponse }
        return (data, response)
    }
}

public struct DeepSeekBalanceClient: Sendable {
    public static let endpoint = URL(string: "https://api.deepseek.com/user/balance")!
    private let loader: DeepSeekAPIKeyLoader
    private let transport: DeepSeekBalanceTransport

    public init(
        loader: DeepSeekAPIKeyLoader = DeepSeekAPIKeyLoader(),
        transport: DeepSeekBalanceTransport = URLSessionDeepSeekBalanceTransport()
    ) {
        self.loader = loader
        self.transport = transport
    }

    public func fetch(now: Date = Date()) async throws -> DeepSeekBalanceSnapshot {
        guard let key = loader.load() else { throw DeepSeekBalanceError.notConfigured }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 8)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport.data(for: request)
        guard (200..<300).contains(response.statusCode) else { throw DeepSeekBalanceError.httpStatus(response.statusCode) }
        guard data.count <= 64 * 1024 else { throw DeepSeekBalanceError.invalidResponse }
        return try DeepSeekBalanceParser.parse(data, fetchedAt: now)
    }
}

public struct DeepSeekBalanceCacheStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
            self.fileURL = support.appendingPathComponent("AgentBar/deepseek-balance.json")
        }
    }

    public func load() throws -> DeepSeekBalanceSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try JSONDecoder().decode(DeepSeekBalanceSnapshot.self, from: Data(contentsOf: fileURL))
    }

    public func save(_ snapshot: DeepSeekBalanceSnapshot) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
    }
}
