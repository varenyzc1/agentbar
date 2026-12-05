import Foundation

/// Reads DeepSeek Harness session logs without writing them or loading credentials.
public struct DeepSeekHarnessUsageParser: ProviderParser {
    public let sourceID = "deepseek-harness"
    public let supportsAppendOnlyParsing = false
    private let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public var scanRoots: [URL] {
        [homeDirectory.appendingPathComponent(".dsh/sessions", isDirectory: true)]
    }

    public func shouldParseFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix("session.v") && name.hasSuffix(".jsonl.zstd")
    }

    public func parseFile(at url: URL, fromOffset: Int64?) throws -> [TokenEntry] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let text = String(decoding: try Self.decompress(data), as: UTF8.self)
        var model = "deepseek-flash"
        var project = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        var attempts: [String: Attempt] = [:]

        for line in text.split(whereSeparator: \.isNewline) {
            guard let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            let type = object["type"] as? String
            if type == "session", let header = object as [String: Any]? {
                if let cwd = header["cwd"] as? String, !cwd.isEmpty {
                    project = URL(fileURLWithPath: cwd).lastPathComponent
                }
            }
            if type == "request/header" {
                let data = object["data"] as? [String: Any]
                let header = data?["header"] as? [String: Any]
                let config = header?["config"] as? [String: Any]
                if let requested = config?["model"] as? String, !requested.isEmpty {
                    model = requested
                }
            }
            guard type == "assistant/message",
                  let data = object["data"] as? [String: Any],
                  let usage = data["usage"] as? [String: Any],
                  let turn = data["turn"] as? Int,
                  let step = data["step"] as? Int,
                  let time = object["time"] as? Double else { continue }

            let input = Self.count(usage["inputTokens"])
            let output = Self.count(usage["outputTokens"])
            let cacheRead = Self.count(usage["cacheReadTokens"])
            let cacheWrite = Self.count(usage["cacheWriteTokens"])
            guard input + output + cacheRead + cacheWrite > 0 else { continue }
            let sessionID = url.deletingLastPathComponent().lastPathComponent
            let key = "\(sessionID):\(turn):\(step)"
            attempts[key] = Attempt(
                model: model,
                project: project,
                timestamp: Date(timeIntervalSince1970: time / 1000),
                input: input,
                output: output,
                cacheRead: cacheRead,
                cacheWrite: cacheWrite,
                dedupKey: "\(sourceID):\(key)"
            )
        }

        return attempts.values.map {
            TokenEntry(
                source: sourceID,
                model: $0.model,
                project: $0.project,
                timestamp: $0.timestamp,
                inputTokens: $0.input,
                outputTokens: $0.output,
                cachedInputTokens: $0.cacheRead,
                cacheCreationInputTokens: $0.cacheWrite,
                dedupKey: $0.dedupKey
            )
        }.sorted { $0.dedupKey < $1.dedupKey }
    }

    private struct Attempt {
        let model: String
        let project: String
        let timestamp: Date
        let input: Int64
        let output: Int64
        let cacheRead: Int64
        let cacheWrite: Int64
        let dedupKey: String
    }

    private static func count(_ value: Any?) -> Int64 {
        let number: Int64
        if let value = value as? Int { number = Int64(value) }
        else if let value = value as? Int64 { number = value }
        else if let value = value as? Double { number = Int64(value) }
        else { number = 0 }
        return max(0, number)
    }

    private static func decompress(_ data: Data) throws -> Data {
        let inputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("agentbar-dsh-\(UUID().uuidString).zst")
        defer { try? FileManager.default.removeItem(at: inputURL) }
        try data.write(to: inputURL, options: .atomic)
        let process = Process()
        let systemZstd = "/usr/bin/zstd"
        let executable = FileManager.default.isExecutableFile(atPath: systemZstd) ? systemZstd : "/opt/homebrew/bin/zstd"
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-dc", "--", inputURL.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let decoded = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ReadError.invalidLog }
        return decoded
    }

    private enum ReadError: LocalizedError {
        case invalidLog

        var errorDescription: String? { "Unable to read the DeepSeek Harness session log" }
    }
}
