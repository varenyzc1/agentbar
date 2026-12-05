import Foundation

public struct UsageScanResult: Equatable, Sendable {
    public var scannedFiles: Int
    public var skippedFiles: Int
    public var parsedEntries: Int
    public var writtenBuckets: Int

    public init(scannedFiles: Int = 0, skippedFiles: Int = 0, parsedEntries: Int = 0, writtenBuckets: Int = 0) {
        self.scannedFiles = scannedFiles
        self.skippedFiles = skippedFiles
        self.parsedEntries = parsedEntries
        self.writtenBuckets = writtenBuckets
    }
}

public final class UsageScanner: @unchecked Sendable {
    private static let scanCacheVersion = "5"

    private let database: UsageDatabase
    private let parsers: [ProviderParser]
    private let fileManager: FileManager
    private let logger: UsageScannerLogger
    private let scanLock = NSLock()

    public init(
        database: UsageDatabase,
        parsers: [ProviderParser]? = nil,
        fileManager: FileManager = .default,
        logger: UsageScannerLogger? = nil
    ) {
        self.database = database
        self.parsers = parsers ?? [
            ClaudeCodeParser(),
            CodexSessionParser(),
            GeminiCLIParser(),
            GrokBuildParser(),
            AntigravityUsageParser(),
            DeepSeekHarnessUsageParser()
        ]
        self.fileManager = fileManager
        self.logger = logger ?? UsageScannerLogger.defaultLogger()
    }

    public func scan() throws -> UsageScanResult {
        scanLock.lock()
        defer { scanLock.unlock() }

        _ = try database.prepareForScan(
            cacheVersion: Self.scanCacheVersion,
            sourceIDs: parsers.map(\.sourceID),
            compatibleVersions: ["4"]
        )

        var result = UsageScanResult()

        for parser in parsers {
            if let antigravity = parser as? AntigravityUsageParser {
                try scanAntigravity(antigravity, result: &result)
                continue
            }
            let codex = parser as? CodexSessionParser
            var files = candidateFiles(for: parser)
            var codexCache: [String: ScanFileRecord] = [:]
            if let codex {
                // A rollout can move into archived_sessions and change its extension.
                var choices: [String: URL] = [:]
                for file in files {
                    let key = codex.sessionKey(for: file)
                    if choices[key] == nil || file.pathExtension.lowercased() == "jsonl" {
                        choices[key] = file
                    }
                }
                files = choices.values.sorted { $0.path < $1.path }
                for cached in try database.scanFiles(source: codex.sourceID) {
                    let key = codex.sessionKey(for: URL(fileURLWithPath: cached.path))
                    guard let chosen = choices[key], codexCache[key]?.path != chosen.path else { continue }
                    if cached.path == chosen.path || cached.lastParsedAt >= (codexCache[key]?.lastParsedAt ?? 0) {
                        codexCache[key] = cached
                    }
                }
            }
            for fileURL in files {
                do {
                    let attrs = try fileManager.attributesOfItem(atPath: fileURL.path)
                    let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                    let modifiedAt = (attrs[.modificationDate] as? Date) ?? Date.distantPast
                    let mtimeNS = Int64(modifiedAt.timeIntervalSince1970 * 1_000_000_000)
                    let cached: ScanFileRecord?
                    if let codex {
                        cached = codexCache[codex.sessionKey(for: fileURL)]
                    } else {
                        cached = try database.scanFile(path: fileURL.path)
                    }

                    if cached?.path == fileURL.path, cached?.size == size, cached?.mtimeNS == mtimeNS {
                        result.skippedFiles += 1
                        continue
                    }

                    let progress = codex == nil ? nil : cached.flatMap {
                        try? JSONDecoder().decode(ScanProgress.self, from: Data($0.parserStateJSON.utf8))
                    }
                    let previousSize = progress?.parsedSize ?? cached?.size ?? 0
                    let entries: [TokenEntry]
                    let parsedSize: Int64
                    let strategy: BucketMergeStrategy
                    if let codex, fileURL.pathExtension.lowercased() == "zst" {
                        let archive = try autoreleasepool { try codex.parseArchive(at: fileURL, fromOffset: previousSize) }
                        entries = archive.entries
                        parsedSize = max(previousSize, archive.decodedSize)
                        strategy = .addDelta
                    } else if codex != nil, let cached, cached.path != fileURL.path {
                        entries = try parser.parseFile(at: fileURL, fromOffset: previousSize)
                        parsedSize = max(previousSize, size)
                        strategy = .addDelta
                    } else {
                        let canReadDelta = parser.supportsAppendOnlyParsing && previousSize > 0 && size > previousSize
                        entries = try parser.parseFile(at: fileURL, fromOffset: canReadDelta ? previousSize : nil)
                        parsedSize = size
                        strategy = canReadDelta || cached == nil ? .addDelta : .maxSnapshot
                    }
                    result.scannedFiles += 1
                    result.parsedEntries += entries.count

                    let record = ScanFileRecord(
                        path: fileURL.path,
                        source: parser.sourceID,
                        size: size,
                        mtimeNS: mtimeNS,
                        parserStateJSON: #"{"parsedSize":\#(parsedSize)}"#,
                        lastParsedAt: Int64(Date().timeIntervalSince1970)
                    )
                    result.writtenBuckets += try database.ingestScannedFile(
                        record, replacing: cached, entries: entries, strategy: strategy
                    )
                } catch {
                    logger.log("Failed to scan \(fileURL.path): \(error.localizedDescription)")
                }
            }
        }

        return result
    }

    private struct ScanProgress: Decodable {
        let parsedSize: Int64
    }

    private func scanAntigravity(_ parser: AntigravityUsageParser, result: inout UsageScanResult) throws {
        var conversations: [String: (url: URL, revision: ConversationRevision)] = [:]
        for url in candidateFiles(for: parser) {
            guard let revision = try? conversationRevision(at: url) else { continue }
            let id = url.deletingPathExtension().lastPathComponent.lowercased()
            if let prior = conversations[id] {
                let priorTime = max(prior.revision.main.mtimeNS, prior.revision.wal?.mtimeNS ?? 0)
                let candidateTime = max(revision.main.mtimeNS, revision.wal?.mtimeNS ?? 0)
                guard candidateTime > priorTime else { continue }
            }
            conversations[id] = (url, revision)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var updates: [ScanFileRecord] = []
        for (id, file) in conversations {
            let key = "\(parser.sourceID):\(id)"
            do {
                let revision = try encoder.encode(file.revision).base64EncodedString()
                let header = #"{"revision":"\#(revision)","entries":"#
                let cached = try database.scanFile(path: key)
                if cached?.parserStateJSON.hasPrefix(header) == true {
                    result.skippedFiles += 1
                    continue
                }
                let entries = try parser.parseFile(at: file.url, fromOffset: nil)
                // A WAL or main-file change between opening and completing the snapshot requires another scan.
                guard try conversationRevision(at: file.url) == file.revision else { continue }
                let snapshot = String(decoding: try encoder.encode(entries), as: UTF8.self)
                result.scannedFiles += 1
                result.parsedEntries += entries.count
                updates.append(ScanFileRecord(
                    path: key,
                    source: parser.sourceID,
                    size: file.revision.main.size,
                    mtimeNS: file.revision.main.mtimeNS,
                    parserStateJSON: header + snapshot + "}",
                    lastParsedAt: Int64(Date().timeIntervalSince1970)
                ))
            } catch {
                logger.log("Failed to scan an Antigravity conversation: \(error.localizedDescription)")
            }
        }
        result.writtenBuckets += try database.replaceConversationSnapshots(source: parser.sourceID, updates: updates)
    }

    private struct FileRevision: Codable, Equatable {
        let size: Int64
        let mtimeNS: Int64
        let inode: UInt64?
    }

    private struct ConversationRevision: Codable, Equatable {
        let path: String
        let main: FileRevision
        let wal: FileRevision?
    }

    private func conversationRevision(at url: URL) throws -> ConversationRevision {
        func revision(at path: String) throws -> FileRevision {
            let attributes = try fileManager.attributesOfItem(atPath: path)
            let modifiedAt = attributes[.modificationDate] as? Date ?? .distantPast
            return FileRevision(
                size: (attributes[.size] as? NSNumber)?.int64Value ?? 0,
                mtimeNS: Int64(modifiedAt.timeIntervalSince1970 * 1_000_000_000),
                inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
            )
        }
        return ConversationRevision(path: url.path, main: try revision(at: url.path), wal: try? revision(at: url.path + "-wal"))
    }

    private func candidateFiles(for parser: ProviderParser) -> [URL] {
        var files: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]

        for root in parser.scanRoots where fileManager.fileExists(atPath: root.path) {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsPackageDescendants]
            ) else {
                continue
            }

            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true, parser.shouldParseFile(fileURL) else { continue }
                files.append(fileURL)
            }
        }

        return files
    }
}

public final class UsageScannerLogger: @unchecked Sendable {
    public let logURL: URL
    private let fileManager: FileManager
    private let lock = NSLock()

    public init(logURL: URL, fileManager: FileManager = .default) {
        self.logURL = logURL
        self.fileManager = fileManager
    }

    public static func defaultLogger() -> UsageScannerLogger {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return UsageScannerLogger(
            logURL: support
                .appendingPathComponent("AgentBar", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("scanner.log")
        )
    }

    public func log(_ message: String) {
        lock.lock()
        defer { lock.unlock() }

        let scrubbed = PrivacyScrubber.scrub(message)
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(scrubbed)\n"
        guard let data = line.data(using: .utf8) else { return }

        do {
            try fileManager.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try data.write(to: logURL, options: .atomic)
            }
        } catch {
            // Logging must never break local usage scanning.
        }
    }
}
