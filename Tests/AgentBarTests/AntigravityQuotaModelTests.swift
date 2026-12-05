import Foundation
import XCTest
@testable import AgentBar
@testable import AgentBarCore

final class AntigravityQuotaModelTests: XCTestCase {
    @MainActor
    func testMenuBarRefreshesQuotaWithHiddenCardAndRetainsItWhenTheClientCloses() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let cache = AntigravityQuotaCacheStore(fileURL: home.appendingPathComponent("antigravity-cache.json"))
        let payload = Data(#"{"response":{"groups":[{"displayName":"Gemini Models","buckets":[{"bucketId":"gemini-weekly","remainingFraction":0.8}]}]}}"#.utf8)
        let snapshot = try AntigravityQuotaSnapshot.parse(payload, source: .desktop)
        let feed = QuotaFeed(snapshot: snapshot)

        func makeModel() -> AgentBarModel {
            AgentBarModel(
                settingsStore: .init(fileURL: home.appendingPathComponent("settings.json"), legacyKey: UUID().uuidString),
                authLoader: .init(environment: { [:] }, homeDirectory: { home }),
                quotaCacheStore: .init(fileURL: home.appendingPathComponent("codex-cache.json")),
                resetCreditsCacheStore: .init(fileURL: home.appendingPathComponent("reset-cache.json")),
                grokAuthLoader: .init(environment: { [:] }, homeDirectory: { home }),
                grokQuotaCacheStore: .init(fileURL: home.appendingPathComponent("grok-cache.json")),
                fetchAntigravityQuota: { try await feed.fetch() },
                antigravityQuotaCacheStore: cache,
                claudeQuotaCacheStore: .init(fileURL: home.appendingPathComponent("claude-cache.json")),
                claudeStatuslineStore: .init(homeDirectory: home),
                database: nil, startsBackgroundTasks: false
            )
        }

        let model = makeModel()
        model.settings.visiblePanelModules = [.summary]
        await model.refresh(force: true)
        XCTAssertEqual(model.antigravityQuotaState, .loading)

        model.settings.antigravityMenuBarQuotaItems = [.init(key: .weekly, isEnabled: true)]
        await model.refresh(force: true)
        XCTAssertEqual(model.antigravityQuotaState, .ready(snapshot, isStale: false))
        XCTAssertEqual(model.menuBarTitle, "Antigravity 7d 80%")
        XCTAssertTrue(model.menuBarTooltip.contains("Gemini Models · Remaining 80%"))

        await model.refresh(force: true)
        XCTAssertEqual(model.antigravityQuotaState, .ready(snapshot, isStale: true))
        XCTAssertEqual(model.menuBarTitle, "Antigravity 7d 80%")
        XCTAssertEqual(makeModel().antigravityQuotaState, .ready(snapshot, isStale: true))

        model.settings.antigravityMenuBarQuotaItems = [.init(key: .weekly, isEnabled: false)]
        XCTAssertFalse(model.menuBarTitle.contains("Antigravity"))
        XCTAssertFalse(model.menuBarTooltip.contains("Gemini Models"))
    }
}

private actor QuotaFeed {
    private var snapshot: AntigravityQuotaSnapshot?

    init(snapshot: AntigravityQuotaSnapshot) {
        self.snapshot = snapshot
    }

    func fetch() throws -> AntigravityQuotaSnapshot {
        guard let snapshot else { throw AntigravityQuotaError.notConfigured }
        self.snapshot = nil
        return snapshot
    }
}
