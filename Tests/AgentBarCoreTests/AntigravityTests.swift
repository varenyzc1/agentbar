import Foundation
import SQLite3
import XCTest
@testable import AgentBarCore

final class AntigravityTests: XCTestCase {
    func testGenerationParserSeparatesCacheAndReasoningAndDeduplicatesRetry() throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let parser = AntigravityUsageParser(homeDirectory: home)
        let file = try conversation(in: parser.scanRoots[0])
        defer { sqlite3_close(file.connection) }
        let usage = number(2, 50) + number(3, 20) + number(4, 8) + number(5, 120)
            + bytes(7, Data("step-bot".utf8)) + number(9, 5) + number(10, 15)
        let retryUsage = number(2, 12) + number(3, 6) + number(9, 2)
        let stepID = Data("step-id".utf8)
        try insertStep(into: file.connection, index: 9, stepID: stepID, usage: usage)
        let chat = bytes(4, usage) + bytes(17, bytes(2, usage)) + bytes(17, bytes(2, retryUsage))
            + bytes(19, Data("gemini-test".utf8))
        let generation = bytes(1, chat) + bytes(4, stepID)
        try execute(file.connection, "INSERT INTO gen_metadata VALUES (1, \(literal(generation)));")

        let entries = try parser.parseFile(at: file.url, fromOffset: nil)

        XCTAssertEqual(entries.count, 2)
        let primary = try XCTUnwrap(entries.first { $0.inputTokens == 50 })
        XCTAssertEqual(primary.timestamp.timeIntervalSince1970, 1_796_000_000)
        XCTAssertEqual(primary.cachedInputTokens, 120)
        XCTAssertEqual(primary.cacheCreationInputTokens, 8)
        XCTAssertEqual(primary.outputTokens, 15)
        XCTAssertEqual(primary.reasoningOutputTokens, 5)
        XCTAssertEqual(primary.model, "gemini-test")
        let retry = try XCTUnwrap(entries.first { $0.inputTokens == 12 })
        XCTAssertEqual(retry.outputTokens, 4)
        XCTAssertEqual(retry.reasoningOutputTokens, 2)
    }

    func testScannerRefreshesWALAndCorrectsOneConversationInSharedBucket() throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let parser = AntigravityUsageParser(homeDirectory: home)
        let first = try conversation(in: parser.scanRoots[0])
        defer { sqlite3_close(first.connection) }
        let second = try conversation(in: parser.scanRoots[0])
        defer { sqlite3_close(second.connection) }
        try execute(first.connection, "PRAGMA journal_mode=WAL;")
        try insertGeneration(into: first.connection, input: 100)
        try insertGeneration(into: second.connection, input: 200)
        try FileManager.default.createDirectory(at: parser.scanRoots[1], withIntermediateDirectories: true)
        // The CLI can contain a desktop conversation with the same session ID.
        let duplicate = parser.scanRoots[1].appendingPathComponent(second.url.lastPathComponent)
        try FileManager.default.copyItem(at: second.url, to: duplicate)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: duplicate.path)

        let database = try UsageDatabase(dbURL: home.appendingPathComponent("agentbar.db"))
        let scanner = UsageScanner(
            database: database,
            parsers: [parser],
            logger: UsageScannerLogger(logURL: home.appendingPathComponent("scanner.log"))
        )
        XCTAssertEqual(try scanner.scan().parsedEntries, 2)
        XCTAssertEqual(try database.usageSummary().allTimeTokens, 300)
        XCTAssertEqual(try scanner.scan().skippedFiles, 2)

        try insertGeneration(into: first.connection, input: 70)
        XCTAssertEqual(try scanner.scan().parsedEntries, 1)
        XCTAssertEqual(try database.usageSummary().allTimeTokens, 270)
        XCTAssertEqual(try scanner.scan().skippedFiles, 2)
    }

    func testDesktopQuotaHandlesZeroMissingResetAndUnknownFraction() throws {
        let payload = Data("""
        {"response":{"groups":[{"displayName":"Gemini Models","buckets":[
          {"bucketId":"weekly","window":"weekly","remainingFraction":0},
          {"bucketId":"five-hour","window":"5h","remaining":{"remainingFraction":0.5,"resetTime":"2026-11-28T10:10:32.123Z"}},
          {"bucketId":"unknown","resetTime":"2026-11-28T10:10:32Z"},
          {"bucketId":"invalid-number","remainingFraction":1.3},
          {"bucketId":"disabled","remainingFraction":1,"disabled":true}
        ]}]},"email":"private@example.com","csrfToken":"sensitive-token"}
        """.utf8)
        let snapshot = try AntigravityQuotaSnapshot.parse(payload, source: .desktop)
        let group = try XCTUnwrap(snapshot.groups.first)
        XCTAssertEqual(group.name, "Gemini Models")
        XCTAssertEqual(group.buckets.map(\.remainingFraction), [0, 0.5, nil, nil])
        XCTAssertNil(group.buckets[0].resetsAt)
        XCTAssertNotNil(group.buckets[1].resetsAt)
        XCTAssertNotNil(group.buckets[2].resetsAt)

        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AntigravityQuotaCacheStore(fileURL: directory.appendingPathComponent("quota.json"))
        try cache.save(snapshot)
        XCTAssertEqual(try cache.load(), snapshot)
        let contents = try String(contentsOf: cache.fileURL, encoding: .utf8)
        XCTAssertFalse(contents.contains("private@example.com"))
        XCTAssertFalse(contents.contains("sensitive-token"))
    }

    func testCLIFallbackUsesTheReadOnlyUsageCommand() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let executable = home.appendingPathComponent("agy")
        let script = """
        #!/bin/sh
        if [ "$#" -eq 1 ] && [ "$1" = "--version" ]; then
          echo 'agy 1.2.2'
          exit
        fi
        [ "$*" = "-p /usage --output-format json" ] || exit 1
        [ "$AGY_CLI_DISABLE_AUTO_UPDATE" = true ] || exit 1
        echo '{"status":"SUCCESS","response":"Gemini Models weekly 80%","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.8}]}]}}}'
        """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let client = AntigravityQuotaClient(homeDirectory: home, environment: ["PATH": home.path + ":/usr/bin:/bin"])
        let snapshot = try await client.fetch()

        XCTAssertEqual(snapshot.source, .cli)
        XCTAssertEqual(snapshot.groups.first?.buckets.first?.remainingFraction, 0.8)
    }

    func testCLIQuotaIgnoresPlainTextResponseField() throws {
        let payload = Data("""
        {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\\tWeekly Limit\\t20%","duration_seconds":1,"command":{"name":"usage","data":{"description":"quota","groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly","window":"weekly","remaining_fraction":0.2,"reset_time":"2026-12-14T06:20:48Z"},{"id":"gemini-5h","name":"Five hour","window":"5h","remaining_fraction":1}]}]}}}
        """.utf8)
        let snapshot = try AntigravityQuotaSnapshot.parse(payload, source: .cli)
        let group = try XCTUnwrap(snapshot.groups.first)
        XCTAssertEqual(group.name, "Gemini Models")
        XCTAssertEqual(group.buckets.map(\.remainingFraction), [0.2, 1])
        XCTAssertEqual(group.buckets.map(\.cadence), [.weekly, .fiveHour])
        XCTAssertNotNil(group.buckets[0].resetsAt)
    }

    func testUnavailableQuotaCannotBeMistakenForZero() {
        let missing = Data(#"{"response":{"groups":[{"buckets":[{"bucketId":"weekly","resetTime":"2026-11-28T10:00:00Z"}]}]}}"#.utf8)
        XCTAssertThrowsError(try AntigravityQuotaSnapshot.parse(missing, source: .desktop))
        let tokenUsage = Data(#"{"status":"SUCCESS","usage":{"input_tokens":1,"total_tokens":1}}"#.utf8)
        XCTAssertThrowsError(try AntigravityQuotaSnapshot.parse(tokenUsage, source: .cli))
    }

    func testSettingsInsertAntigravityAfterExistingQuotaModulesOnce() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(
            #"{"panelModuleLayoutVersion":2,"visiblePanelModules":["summary","grokQuota","heatmap"]}"#.utf8
        ))
        XCTAssertEqual(settings.visiblePanelModules, [.summary, .grokQuota, .antigravityQuota, .deepseekQuota, .heatmap])
        var hidden = settings
        hidden.visiblePanelModules.removeAll { $0 == .antigravityQuota }
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(hidden)), hidden)
    }

    func testMenuBarUsesLowestMeasuredRemainingQuotaPerWindow() throws {
        let data = Data("""
        {"response":{"groups":[
          {"displayName":"Gemini Models","buckets":[
            {"bucketId":"gemini-5h","window":"5h","remainingFraction":0.7},
            {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.6}
          ]},
          {"displayName":"Claude and GPT models","buckets":[
            {"bucketId":"3p-5h","window":"5h","remainingFraction":0.3},
            {"bucketId":"3p-weekly","window":"weekly","remainingFraction":0.8}
          ]},
          {"displayName":"Other models","buckets":[
            {"bucketId":"other-5h","window":"5h","remainingFraction":0,"resetTime":"2026-11-27T15:00:00Z"},
            {"bucketId":"other-weekly","window":"weekly","remainingAmount":10}
          ]}
        ]}}
        """.utf8)
        let snapshot = try AntigravityQuotaSnapshot.parse(data, source: .desktop)
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-28T15:00:00Z"))
        let items: [AntigravityMenuBarQuotaItem] = [
            .init(key: .fiveHour, isEnabled: true),
            .init(key: .weekly, basis: .used, isEnabled: true)
        ]

        XCTAssertEqual(snapshot.mostConstrainedBucket(for: .fiveHour, now: now)?.group.name, "Claude and GPT models")
        XCTAssertEqual(snapshot.mostConstrainedBucket(for: .weekly, now: now)?.group.name, "Gemini Models")
        XCTAssertEqual(MenuBarQuotaPresentation.antigravityTitles(items: items, snapshot: snapshot, now: now), [
            "Antigravity 5h 30%", "7d 40%"
        ])
    }

    func testMenuBarKeepsWeeklyLabelWhenFiveHourWindowIsUnavailable() throws {
        let data = Data(#"{"response":{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":0}]}]}}"#.utf8)
        let snapshot = try AntigravityQuotaSnapshot.parse(data, source: .desktop)
        let items: [AntigravityMenuBarQuotaItem] = [
            .init(key: .fiveHour, isEnabled: true),
            .init(key: .weekly, isEnabled: true)
        ]

        XCTAssertEqual(MenuBarQuotaPresentation.antigravityTitles(items: items, snapshot: snapshot, now: Date()), [
            "Antigravity 7d 0%"
        ])
    }

    func testMenuBarSettingsDefaultToHiddenAndSaveIndependentPreferences() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"panelModuleLayoutVersion":3}"#.utf8))
        XCTAssertEqual(old.antigravityMenuBarQuotaItems, AntigravityMenuBarQuotaItem.defaults)
        XCTAssertTrue(old.antigravityMenuBarQuotaItems.allSatisfy { !$0.isEnabled })

        let weekly = AntigravityMenuBarQuotaItem(key: .weekly, basis: .used, isEnabled: true, displayStyle: .compact)
        let settings = AppSettings(antigravityMenuBarQuotaItems: [.init(key: .weekly), weekly])
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(roundTrip.antigravityMenuBarQuotaItems, [.init(key: .fiveHour), weekly])
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func conversation(in directory: URL) throws -> (url: URL, connection: OpaquePointer) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("db")
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &connection), SQLITE_OK)
        let db = try XCTUnwrap(connection)
        try execute(db, """
            CREATE TABLE steps (idx INTEGER PRIMARY KEY, metadata BLOB);
            CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB);
            """)
        return (url, db)
    }

    private func insertStep(into db: OpaquePointer, index: Int, stepID: Data, usage: Data) throws {
        let metadata = bytes(1, number(1, 1_796_000_000)) + bytes(9, usage) + bytes(12, stepID)
        try execute(db, "INSERT OR REPLACE INTO steps VALUES (\(index), \(literal(metadata)));")
    }

    private func insertGeneration(into db: OpaquePointer, input: UInt64) throws {
        let stepID = Data("step-id".utf8)
        let usage = number(2, input)
        try insertStep(into: db, index: 1, stepID: stepID, usage: usage)
        let data = bytes(1, bytes(4, usage) + bytes(19, Data("gemini-test".utf8))) + bytes(4, stepID)
        try execute(db, "INSERT OR REPLACE INTO gen_metadata VALUES (1, \(literal(data)));")
    }

    private func execute(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw UsageDatabaseError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func literal(_ data: Data) -> String {
        "X'" + data.map { String(format: "%02x", $0) }.joined() + "'"
    }

    private func number(_ field: UInt64, _ value: UInt64) -> Data {
        varint(field << 3) + varint(value)
    }

    private func bytes(_ field: UInt64, _ data: Data) -> Data {
        varint(field << 3 | 2) + varint(UInt64(data.count)) + data
    }

    private func varint(_ value: UInt64) -> Data {
        var remainder = value
        var bytes = Data()
        while remainder > 127 {
            bytes.append(UInt8(remainder & 127) | 128)
            remainder >>= 7
        }
        bytes.append(UInt8(remainder))
        return bytes
    }
}
