import Darwin
import Foundation

public enum AntigravityQuotaWindow: String, Codable, CaseIterable, Identifiable, Sendable {
    case fiveHour = "5h"
    case weekly = "7d"

    public var id: String { rawValue }
}

public struct AntigravityQuotaSnapshot: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable {
        case desktop
        case cli
    }

    public struct Group: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let buckets: [Bucket]
    }

    public struct Bucket: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let window: String?
        public let remainingFraction: Double?
        public let remainingAmount: Double?
        public let resetsAt: Date?

        public var cadence: AntigravityQuotaWindow? {
            let value = window?.lowercased() ?? id.split(separator: "-").last?.lowercased()
            switch value {
            case "5h", "session", "five_hour", "five_hour_window", "quota_window_five_hour":
                return .fiveHour
            case "weekly", "week", "7d", "quota_window_weekly":
                return .weekly
            default:
                return nil
            }
        }
    }

    public let source: Source
    public let groups: [Group]
    public let fetchedAt: Date

    public func mostConstrainedBucket(
        for window: AntigravityQuotaWindow, now: Date
    ) -> (group: Group, bucket: Bucket, remainingFraction: Double)? {
        groups.flatMap { group in
            group.buckets.compactMap { bucket -> (group: Group, bucket: Bucket, remainingFraction: Double)? in
                guard bucket.cadence == window,
                      bucket.resetsAt.map({ $0 > now }) ?? true,
                      let fraction = bucket.remainingFraction, (0...1).contains(fraction) else { return nil }
                return (group, bucket, fraction)
            }
        }.min { $0.remainingFraction < $1.remainingFraction }
    }

    static func parse(_ data: Data, source: Source, fetchedAt: Date = Date()) throws -> Self {
        let decoder = JSONDecoder()
        let report: Report?
        switch source {
        case .desktop:
            report = try decoder.decode(DesktopEnvelope.self, from: data).response
        case .cli:
            // agy puts a plain-text table in `response`. The quota object is `command.data`.
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let envelope = try decoder.decode(CLIEnvelope.self, from: data)
            guard envelope.status == "SUCCESS", let command = envelope.command,
                  command.name == "usage" || command.name == "quota" else {
                throw AntigravityQuotaError.unavailable
            }
            report = command.data
        }

        var groupIDs = Set<String>()
        let groups = (report?.groups ?? []).compactMap { raw -> Group? in
            var bucketIDs = Set<String>()
            let buckets = (raw.buckets ?? []).compactMap { bucket -> Bucket? in
                guard bucket.disabled != true, bucket.remaining?.disabled != true,
                      let id = label(bucket.bucketId ?? bucket.id), bucketIDs.insert(id).inserted else { return nil }
                let fraction = bucket.remainingFraction ?? bucket.remaining?.remainingFraction
                let amount = bucket.remainingAmount ?? bucket.remaining?.remainingAmount
                let reset = bucket.resetTime ?? bucket.remaining?.resetTime
                return Bucket(
                    id: id,
                    name: label(bucket.displayName ?? bucket.name) ?? id,
                    window: label(bucket.window),
                    remainingFraction: fraction.flatMap { (0...1).contains($0) ? $0 : nil },
                    remainingAmount: amount.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
                    resetsAt: reset.flatMap { parseDate($0) }
                )
            }
            guard let firstBucket = buckets.first else { return nil }
            let id = label(raw.groupId ?? raw.id) ?? firstBucket.id
            guard groupIDs.insert(id).inserted else { return nil }
            return Group(id: id, name: label(raw.displayName ?? raw.name) ?? id, buckets: buckets)
        }

        guard groups.contains(where: { $0.buckets.contains { $0.remainingFraction != nil || $0.remainingAmount != nil } }) else {
            throw AntigravityQuotaError.unavailable
        }
        return Self(source: source, groups: groups, fetchedAt: fetchedAt)
    }

    private static func label(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 100,
              !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return PrivacyScrubber.scrub(trimmed)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }

    private struct DesktopEnvelope: Decodable {
        var response: Report?
    }

    private struct CLIEnvelope: Decodable {
        var status: String?
        var command: Command?
    }

    private struct Command: Decodable {
        var name: String?
        var data: Report?
    }

    private struct Report: Decodable {
        var groups: [RawGroup]?
    }

    private struct RawGroup: Decodable {
        var groupId: String?
        var id: String?
        var name: String?
        var displayName: String?
        var buckets: [RawBucket]?
    }

    private struct RawBucket: Decodable {
        var bucketId: String?
        var id: String?
        var name: String?
        var displayName: String?
        var window: String?
        var remainingFraction: Double?
        var remainingAmount: Double?
        var resetTime: String?
        var disabled: Bool?
        var remaining: Remaining?
    }

    private struct Remaining: Decodable {
        var remainingFraction: Double?
        var remainingAmount: Double?
        var resetTime: String?
        var disabled: Bool?
    }
}

public struct AntigravityQuotaCacheStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        self.fileURL = fileURL ?? support.appendingPathComponent("AgentBar/antigravity-quota-cache.json")
    }

    public func load() throws -> AntigravityQuotaSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try JSONDecoder().decode(AntigravityQuotaSnapshot.self, from: Data(contentsOf: fileURL))
    }

    public func save(_ snapshot: AntigravityQuotaSnapshot) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
    }
}

public enum AntigravityQuotaError: Error {
    case unavailable
    case notConfigured
}

public struct AntigravityQuotaClient: Sendable {
    private let homeDirectory: URL
    private let environment: [String: String]
    private static let responseLimit = 1_048_576

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func fetch() async throws -> AntigravityQuotaSnapshot {
        let discovery = Task.detached(priority: .utility) { desktopEndpoints() }
        let endpoints = await withTaskCancellationHandler {
            await discovery.value
        } onCancel: {
            discovery.cancel()
        }

        for endpoint in endpoints {
            try Task.checkCancellation()
            if let snapshot = try? await fetchDesktop(endpoint) { return snapshot }
        }
        try Task.checkCancellation()
        guard let executable = cliExecutable() else {
            throw endpoints.isEmpty ? AntigravityQuotaError.notConfigured : AntigravityQuotaError.unavailable
        }
        let task = Task.detached(priority: .utility) { try fetchCLI(executable) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private struct Registry: Decodable {
        let pid: Int32
        let httpsPort: Int?
        let httpPort: Int?
        let csrfToken: String
    }

    private struct Endpoint: Sendable {
        let port: Int
        let scheme: String
        let csrfToken: String
    }

    private func desktopEndpoints() -> [Endpoint] {
        let directory = homeDirectory.appendingPathComponent(".gemini/antigravity/daemon", isDirectory: true)
        let manager = FileManager.default
        let urls = (try? manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var endpoints: [Endpoint] = []
        for url in urls where url.lastPathComponent.hasPrefix("hub_") && url.pathExtension == "json" {
            guard !Task.isCancelled,
                  let resources = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  resources.isRegularFile == true, resources.isSymbolicLink != true,
                  let attributes = try? manager.attributesOfItem(atPath: url.path),
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  let size = (attributes[.size] as? NSNumber)?.intValue, (1...65_536).contains(size),
                  let data = try? Data(contentsOf: url),
                  let registry = try? JSONDecoder().decode(Registry.self, from: data),
                  registry.pid > 1, registry.csrfToken.utf8.count <= 512,
                  !registry.csrfToken.isEmpty,
                  !registry.csrfToken.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  Self.isDesktopServer(pid: registry.pid) else { continue }

            let listeners = try? Self.run(
                URL(fileURLWithPath: "/usr/sbin/lsof"),
                ["-nP", "-a", "-p", String(registry.pid), "-iTCP", "-sTCP:LISTEN", "-Fn"],
                timeout: 2
            )
            let localSockets = Set(listeners.map { String(decoding: $0, as: UTF8.self).split(separator: "\n").map(String.init) } ?? [])
            for (scheme, port) in [("https", registry.httpsPort), ("http", registry.httpPort)] {
                guard let port, (1...65535).contains(port), localSockets.contains("n127.0.0.1:\(port)") else { continue }
                endpoints.append(Endpoint(port: port, scheme: scheme, csrfToken: registry.csrfToken))
            }
        }
        return endpoints
    }

    private static func isDesktopServer(pid: Int32) -> Bool {
        var info = proc_bsdinfo()
        let infoSize = MemoryLayout<proc_bsdinfo>.size
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(infoSize)) == infoSize,
              info.pbi_uid == getuid() else { return false }

        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let suffix = "/Contents/Resources/bin/language_server"
        let path = String(cString: buffer)
        guard path.hasSuffix(suffix) else { return false }
        let app = URL(fileURLWithPath: String(path.dropLast(suffix.count)), isDirectory: true)
        return Bundle(url: app)?.bundleIdentifier == "com.google.antigravity"
    }

    private func fetchDesktop(_ endpoint: Endpoint) async throws -> AntigravityQuotaSnapshot {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        let session = URLSession(configuration: config, delegate: LoopbackDelegate(port: endpoint.port), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let route = "/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"
        guard let url = URL(string: "\(endpoint.scheme)://127.0.0.1:\(endpoint.port)\(route)") else {
            throw AntigravityQuotaError.unavailable
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")

        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= Self.responseLimit else { throw AntigravityQuotaError.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.responseLimit else { throw AntigravityQuotaError.unavailable }
            data.append(byte)
        }
        return try AntigravityQuotaSnapshot.parse(data, source: .desktop)
    }

    private final class LoopbackDelegate: NSObject, URLSessionTaskDelegate {
        let port: Int

        init(port: Int) { self.port = port }

        func urlSession(
            _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
            completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            let space = challenge.protectionSpace
            guard space.host == "127.0.0.1", space.port == port,
                  space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private func cliExecutable() -> URL? {
        let searchPaths = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let locations = [homeDirectory.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        return (searchPaths + locations).lazy
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0).appendingPathComponent("agy") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func fetchCLI(_ executable: URL) throws -> AntigravityQuotaSnapshot {
        let manager = FileManager.default
        let workspace = manager.temporaryDirectory.appendingPathComponent("agentbar-agy-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: workspace) }

        // An expired CLI login should leave the menu bar refresh in a recoverable state.
        for launcher in ["open", "xdg-open"] {
            try manager.createSymbolicLink(atPath: workspace.appendingPathComponent(launcher).path, withDestinationPath: "/usr/bin/false")
        }
        var environment = self.environment
        environment["PATH"] = workspace.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["BROWSER"] = "/usr/bin/false"
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        let version = try Self.run(executable, ["--version"], timeout: 3, directory: workspace, environment: environment)
        let versionOutput = String(decoding: version, as: UTF8.self)
        guard let range = versionOutput.range(of: #"[0-9]+\.[0-9]+\.[0-9]+"#, options: .regularExpression),
              String(versionOutput[range]).compare("1.1.11", options: .numeric) != .orderedAscending else {
            throw AntigravityQuotaError.unavailable
        }
        let data = try Self.run(
            executable, ["-p", "/usage", "--output-format", "json"],
            timeout: 20, directory: workspace, environment: environment
        )
        return try AntigravityQuotaSnapshot.parse(data, source: .cli)
    }

    private static func run(
        _ executable: URL, _ arguments: [String], timeout: TimeInterval,
        directory: URL? = nil, environment: [String: String]? = nil
    ) throws -> Data {
        try Task.checkCancellation()
        let process = Process()
        let stdout = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        try process.run()
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        // The parent must drop its write end, or EOF never arrives and read can block past the timeout.
        try? stdout.fileHandleForWriting.close()
        let descriptor = stdout.fileHandleForReading.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
            throw AntigravityQuotaError.unavailable
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8_192)
        while true {
            try Task.checkCancellation()
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw AntigravityQuotaError.unavailable }
            var pollInfo = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pollInfo, 1, Int32(min(remaining * 1000, 200)))
            if ready == 0 { continue }
            if ready < 0 {
                if errno == EINTR { continue }
                throw AntigravityQuotaError.unavailable
            }
            let count = read(descriptor, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= responseLimit else { throw AntigravityQuotaError.unavailable }
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 {
                break
            } else if errno == EAGAIN || errno == EINTR {
                if !process.isRunning { break }
            } else {
                throw AntigravityQuotaError.unavailable
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw AntigravityQuotaError.unavailable }
        return data
    }
}
