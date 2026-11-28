import CryptoKit
import Foundation
import SQLite3

/// Antigravity stores generation metadata as protobuf messages in its conversation databases.
public struct AntigravityUsageParser: ProviderParser {
    public let sourceID = "antigravity"
    public let supportsAppendOnlyParsing = false
    private let geminiDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        geminiDirectory = homeDirectory.appendingPathComponent(".gemini", isDirectory: true)
    }

    public var scanRoots: [URL] {
        ["antigravity", "antigravity-cli", "antigravity-ide"].map {
            geminiDirectory.appendingPathComponent($0).appendingPathComponent("conversations", isDirectory: true)
        }
    }

    public func shouldParseFile(_ url: URL) -> Bool {
        url.pathExtension == "db" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil
    }

    public func parseFile(at url: URL, fromOffset: Int64?) throws -> [TokenEntry] {
        var connection: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        let status = sqlite3_open_v2(url.absoluteString + "?mode=ro", &connection, flags, nil)
        defer { sqlite3_close(connection) }
        guard status == SQLITE_OK, let connection else { throw ReadError.database }
        sqlite3_busy_timeout(connection, 400)
        sqlite3_limit(connection, SQLITE_LIMIT_LENGTH, 8 * 1024 * 1024)
        guard sqlite3_exec(connection, "PRAGMA trusted_schema=OFF; BEGIN;", nil, nil, nil) == SQLITE_OK else {
            throw ReadError.database
        }

        var steps: [Data: [Step]] = [:]
        try readRows(connection, sql: "SELECT idx, metadata FROM steps WHERE metadata IS NOT NULL") { _, blob in
            let metadata = try Proto(blob)
            guard let id = metadata.bytes(12), !id.isEmpty else { return }
            let usage = try metadata.message(9)
            let date = try metadata.message(1)?.timestamp ?? metadata.message(8)?.timestamp
            steps[id, default: []].append(Step(date: date, botID: usage?.bytes(7)))
        }

        let conversation = url.deletingPathExtension().lastPathComponent.lowercased()
        var entries: [String: TokenEntry] = [:]
        try readRows(connection, sql: "SELECT idx, data FROM gen_metadata") { index, blob in
            let generation = try Proto(blob)
            for (generationIndex, chat) in try generation.messages(1).enumerated() {
                let primary = chat.bytes(4)
                let retries = try chat.messages(17).map { $0.bytes(2) }
                var attempts = Set<Data>()
                for (attempt, payload) in ([primary] + retries).enumerated() {
                    // The retries array can include the final response already stored as the primary usage.
                    guard let payload, attempts.insert(payload).inserted else { continue }
                    let usage = try Proto(payload)
                    guard let counts = try Counts(usage) else { continue }
                    let recordedDate = try chat.message(9)?.message(4)?.timestamp
                    let candidates = generation.bytes(4).flatMap { steps[$0] } ?? []
                    let botID = usage.bytes(7)
                    let exact = candidates.filter { botID != nil && $0.botID == botID }
                    let matching = exact.isEmpty ? candidates : exact
                    let stepDate = matching.count == 1 ? matching.first?.date : nil
                    guard let date = recordedDate ?? stepDate else { throw ReadError.missingTimestamp }

                    let model = chat.label(19) ?? chat.label(21)
                        ?? (usage.number(1) ?? chat.number(3)).flatMap { $0 > 0 ? "antigravity-model-\($0)" : nil }
                        ?? "unknown"
                    let responseID = usage.bytes(11).flatMap { $0.isEmpty ? nil : $0 }
                    let key = responseID.map { "response:" + Data(SHA256.hash(data: $0)).base64EncodedString() }
                        ?? "generation:\(index):\(generationIndex):\(attempt)"
                    let entry = TokenEntry(
                        source: sourceID,
                        model: model,
                        project: "unknown",
                        timestamp: date,
                        inputTokens: counts.input,
                        outputTokens: counts.output,
                        cachedInputTokens: counts.cacheRead,
                        cacheCreationInputTokens: counts.cacheCreation,
                        reasoningOutputTokens: counts.reasoning,
                        dedupKey: "\(sourceID):\(conversation):\(key)"
                    )
                    if entries[entry.dedupKey]?.totalTokens ?? 0 < entry.totalTokens {
                        entries[entry.dedupKey] = entry
                    }
                }
            }
        }
        return entries.values.sorted { $0.dedupKey < $1.dedupKey }
    }

    private func readRows(_ connection: OpaquePointer, sql: String, row: (Int64, Data) throws -> Void) throws {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK else { throw ReadError.database }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            guard let bytes = sqlite3_column_blob(statement, 1) else { throw ReadError.invalidMetadata }
            try row(sqlite3_column_int64(statement, 0), Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 1))))
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw ReadError.database }
    }

    private struct Step {
        let date: Date?
        let botID: Data?
    }

    private struct Counts {
        let input: Int64
        let output: Int64
        let cacheRead: Int64
        let cacheCreation: Int64
        let reasoning: Int64

        init?(_ usage: Proto) throws {
            func count(_ field: UInt64) throws -> Int64 {
                // Leave ample room for sums across requests while rejecting damaged counters.
                let value = usage.number(field) ?? 0
                guard value <= UInt64(Int32.max) else { throw ReadError.invalidMetadata }
                return Int64(value)
            }
            input = try count(2)
            cacheCreation = try count(4)
            cacheRead = try count(5)
            reasoning = try count(9)
            if usage.number(10) != nil {
                output = try count(10)
            } else {
                output = max(0, try count(3) - reasoning)
            }
            guard input + output + cacheRead + cacheCreation + reasoning > 0 else { return nil }
        }
    }

    private enum ReadError: LocalizedError {
        case database
        case invalidMetadata
        case missingTimestamp

        var errorDescription: String? {
            switch self {
            case .database: return "Unable to read the Antigravity conversation database"
            case .invalidMetadata: return "Unsupported Antigravity generation metadata"
            case .missingTimestamp: return "Antigravity generation timestamp is unavailable"
            }
        }
    }

    private struct Proto {
        private enum Field {
            case number(UInt64)
            case bytes(Data)
        }

        private var fields: [UInt64: [Field]] = [:]

        init(_ data: Data) throws {
            var offset = data.startIndex
            func varint() throws -> UInt64 {
                var value: UInt64 = 0
                for shift in stride(from: 0, to: 64, by: 7) {
                    guard offset < data.endIndex else { throw ReadError.invalidMetadata }
                    let byte = data[offset]
                    offset += 1
                    guard shift < 63 || byte <= 1 else { throw ReadError.invalidMetadata }
                    value |= UInt64(byte & 0x7f) << shift
                    if byte & 0x80 == 0 { return value }
                }
                throw ReadError.invalidMetadata
            }

            while offset < data.endIndex {
                let tag = try varint()
                let field = tag >> 3
                guard field > 0 else { throw ReadError.invalidMetadata }
                switch tag & 7 {
                case 0:
                    fields[field, default: []].append(.number(try varint()))
                case 2:
                    let length = try varint()
                    guard length <= UInt64(data.endIndex - offset) else { throw ReadError.invalidMetadata }
                    let end = offset + Int(length)
                    fields[field, default: []].append(.bytes(data[offset..<end]))
                    offset = end
                case 1, 5:
                    let length = tag & 7 == 1 ? 8 : 4
                    guard length <= data.endIndex - offset else { throw ReadError.invalidMetadata }
                    offset += length
                default:
                    throw ReadError.invalidMetadata
                }
            }
        }

        func number(_ field: UInt64) -> UInt64? {
            guard case let .number(value)? = fields[field]?.last else { return nil }
            return value
        }

        func bytes(_ field: UInt64) -> Data? {
            guard case let .bytes(value)? = fields[field]?.last else { return nil }
            return value
        }

        func message(_ field: UInt64) throws -> Proto? {
            try bytes(field).map(Proto.init)
        }

        func messages(_ field: UInt64) throws -> [Proto] {
            try (fields[field] ?? []).compactMap {
                guard case let .bytes(value) = $0 else { return nil }
                return try Proto(value)
            }
        }

        func label(_ field: UInt64) -> String? {
            guard let data = bytes(field), !data.isEmpty, data.count <= 256,
                  let value = String(data: data, encoding: .utf8),
                  !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var timestamp: Date? {
            guard let seconds = number(1), seconds > 0, seconds <= 253_402_300_799 else { return nil }
            let nanos = number(2) ?? 0
            guard nanos < 1_000_000_000 else { return nil }
            return Date(timeIntervalSince1970: Double(seconds) + Double(nanos) / 1_000_000_000)
        }
    }
}
