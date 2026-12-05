import XCTest
@testable import AgentBarCore

final class DeepSeekHarnessTests: XCTestCase {
    func testBalanceParserReadsGrantedAndToppedUpAmounts() throws {
        let payload = Data(#"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"110.00","granted_balance":"10.00","topped_up_balance":"100.00"}]}"#.utf8)
        let snapshot = try DeepSeekBalanceParser.parse(payload, fetchedAt: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(snapshot.currency, "CNY")
        XCTAssertEqual(snapshot.total, 110)
        XCTAssertEqual(snapshot.granted, 10)
        XCTAssertEqual(snapshot.toppedUp, 100)
        XCTAssertTrue(snapshot.isAvailable)
    }

    func testAPIKeyLoaderReadsQuotedEnvironmentFileWithoutLoggingIt() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".dsh"), withIntermediateDirectories: true)
        try "DEEPSEEK_API_KEY=\"sk-test\"\n".write(to: home.appendingPathComponent(".dsh/.env"), atomically: true, encoding: .utf8)
        let key = DeepSeekAPIKeyLoader(environment: [:], homeDirectory: home).load()
        XCTAssertEqual(key, "sk-test")
    }

    func testAPIKeyLoaderReadsHarnessCredentialReferenceAndIgnoresOtherRecords() throws {
        let home = try temporaryHome()
        let credentials = """
        version: 1
        refs:
          DEEPSEEK_API_KEY: "sk-test"
          OTHER_KEY: sk-other
        records:
          deepseek-account-platform/default:
            payload:
              token: platform-token
        """
        try credentials.write(to: home.appendingPathComponent(".dsh/.credentials.yaml"), atomically: true, encoding: .utf8)
        let key = DeepSeekAPIKeyLoader(environment: [:], homeDirectory: home).load()
        XCTAssertEqual(key, "sk-test")
    }

    func testAPIKeyLoaderPrefersEnvironmentAndSkipsNonKeyReferences() throws {
        let home = try temporaryHome()
        try "refs:\n  DEEPSEEK_API_KEY: magpie\n".write(
            to: home.appendingPathComponent(".dsh/.credentials.yaml"), atomically: true, encoding: .utf8
        )
        XCTAssertNil(DeepSeekAPIKeyLoader(environment: [:], homeDirectory: home).load())
        let override = DeepSeekAPIKeyLoader(environment: ["DEEPSEEK_API_KEY": "sk-env"], homeDirectory: home).load()
        XCTAssertEqual(override, "sk-env")
    }

    private func temporaryHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".dsh"), withIntermediateDirectories: true)
        return home
    }
}
