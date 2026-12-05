import Foundation

public enum MenuBarMetric: String, Codable, CaseIterable, Identifiable, Sendable {
    case usedTokens
    case usedCost
    case remainingPercent

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .usedTokens:
            return "Used tokens"
        case .usedCost:
            return "Used cost"
        case .remainingPercent:
            return "Remaining"
        }
    }
}

public enum CodexMenuBarMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case plan
    case alerts
    case iconOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .plan:
            return "Plan"
        case .alerts:
            return "Alerts"
        case .iconOnly:
            return "Usage"
        }
    }
}

public enum CodexQuotaPercentBasis: String, Codable, CaseIterable, Identifiable, Sendable {
    case used
    case remaining

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .used:
            return "Used"
        case .remaining:
            return "Remaining"
        }
    }
}

public enum MenuBarQuotaDisplayStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case detailed
    case compact

    public var id: String { rawValue }
}

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .english:
            return "English"
        case .simplifiedChinese:
            return "中文"
        }
    }
}

public enum PanelModule: String, Codable, CaseIterable, Identifiable, Sendable {
    case summary
    case details
    case trend
    case yearlyTrend
    case codexQuota
    case claudeQuota
    case grokQuota
    case antigravityQuota
    case deepseekQuota
    case heatmap

    public var id: String { rawValue }

    public static let defaults: [PanelModule] = [
        .summary, .codexQuota, .claudeQuota, .antigravityQuota, .grokQuota, .deepseekQuota,
        .details, .trend, .yearlyTrend, .heatmap
    ]

    public static func normalized(_ modules: [PanelModule]) -> [PanelModule] {
        var seen = Set<PanelModule>()
        return modules.filter { module in
            guard allCases.contains(module), !seen.contains(module) else {
                return false
            }
            seen.insert(module)
            return true
        }
    }
}

public struct CodexMenuBarQuotaItem: Codable, Equatable, Identifiable, Sendable {
    public var id: CodexQuotaKey { key }

    public var key: CodexQuotaKey
    public var basis: CodexQuotaPercentBasis
    public var isEnabled: Bool
    public var displayStyle: MenuBarQuotaDisplayStyle

    public init(
        key: CodexQuotaKey,
        basis: CodexQuotaPercentBasis = .used,
        isEnabled: Bool = true,
        displayStyle: MenuBarQuotaDisplayStyle = .compact
    ) {
        self.key = key
        self.basis = basis
        self.isEnabled = isEnabled
        self.displayStyle = displayStyle
    }

    enum CodingKeys: String, CodingKey { case key, basis, isEnabled, displayStyle }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            key: try container.decode(CodexQuotaKey.self, forKey: .key),
            basis: try container.decodeIfPresent(CodexQuotaPercentBasis.self, forKey: .basis) ?? .used,
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true,
            displayStyle: try container.decodeIfPresent(MenuBarQuotaDisplayStyle.self, forKey: .displayStyle) ?? .compact
        )
    }

    public static let supportedKeys: [CodexQuotaKey] = [.fiveHour, .sevenDay]

    public static let defaults: [CodexMenuBarQuotaItem] = [
        CodexMenuBarQuotaItem(key: .fiveHour),
        CodexMenuBarQuotaItem(key: .sevenDay)
    ]

    public static func normalized(_ items: [CodexMenuBarQuotaItem]) -> [CodexMenuBarQuotaItem] {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
        return supportedKeys.map { key in
            guard var item = byKey[key] else {
                return CodexMenuBarQuotaItem(key: key)
            }
            item.key = key
            return item
        }
    }
}

public struct ClaudeMenuBarQuotaItem: Codable, Equatable, Identifiable, Sendable {
    public var id: ClaudeQuotaKey { key }
    public var key: ClaudeQuotaKey
    public var basis: CodexQuotaPercentBasis
    public var isEnabled: Bool
    public var displayStyle: MenuBarQuotaDisplayStyle

    public init(
        key: ClaudeQuotaKey,
        basis: CodexQuotaPercentBasis = .used,
        isEnabled: Bool = false,
        displayStyle: MenuBarQuotaDisplayStyle = .detailed
    ) {
        self.key = key
        self.basis = basis
        self.isEnabled = isEnabled
        self.displayStyle = displayStyle
    }

    enum CodingKeys: String, CodingKey { case key, basis, isEnabled, displayStyle }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            key: try container.decode(ClaudeQuotaKey.self, forKey: .key),
            basis: try container.decodeIfPresent(CodexQuotaPercentBasis.self, forKey: .basis) ?? .used,
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            displayStyle: try container.decodeIfPresent(MenuBarQuotaDisplayStyle.self, forKey: .displayStyle) ?? .detailed
        )
    }

    public static let supportedKeys: [ClaudeQuotaKey] = [.fiveHour, .sevenDay]
    public static let defaults = supportedKeys.map { ClaudeMenuBarQuotaItem(key: $0) }

    public static func normalized(_ items: [ClaudeMenuBarQuotaItem]) -> [ClaudeMenuBarQuotaItem] {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
        return supportedKeys.map { byKey[$0] ?? ClaudeMenuBarQuotaItem(key: $0) }
    }
}

public struct AntigravityMenuBarQuotaItem: Codable, Equatable, Identifiable, Sendable {
    public var id: AntigravityQuotaWindow { key }
    public var key: AntigravityQuotaWindow
    public var basis: CodexQuotaPercentBasis
    public var isEnabled: Bool
    public var displayStyle: MenuBarQuotaDisplayStyle

    public init(
        key: AntigravityQuotaWindow,
        basis: CodexQuotaPercentBasis = .remaining,
        isEnabled: Bool = false,
        displayStyle: MenuBarQuotaDisplayStyle = .detailed
    ) {
        self.key = key
        self.basis = basis
        self.isEnabled = isEnabled
        self.displayStyle = displayStyle
    }

    enum CodingKeys: String, CodingKey { case key, basis, isEnabled, displayStyle }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            key: try container.decode(AntigravityQuotaWindow.self, forKey: .key),
            basis: try container.decodeIfPresent(CodexQuotaPercentBasis.self, forKey: .basis) ?? .remaining,
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            displayStyle: try container.decodeIfPresent(MenuBarQuotaDisplayStyle.self, forKey: .displayStyle) ?? .detailed
        )
    }

    public static let defaults = AntigravityQuotaWindow.allCases.map { AntigravityMenuBarQuotaItem(key: $0) }

    public static func normalized(_ items: [AntigravityMenuBarQuotaItem]) -> [AntigravityMenuBarQuotaItem] {
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
        return defaults.map { byKey[$0.key] ?? $0 }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var menuBarMetric: MenuBarMetric
    public var codexMenuBarMode: CodexMenuBarMode
    public var codexMenuBarQuotaItems: [CodexMenuBarQuotaItem]
    public var codexMenuBarShowsQuotaLabels: Bool
    public var codexMenuBarShowsLocalUsage: Bool
    public var grokQuotaPercentBasis: CodexQuotaPercentBasis
    public var grokMenuBarShowsQuota: Bool
    public var grokMenuBarDisplayStyle: MenuBarQuotaDisplayStyle
    public var antigravityMenuBarQuotaItems: [AntigravityMenuBarQuotaItem]
    public var claudeQuotaPercentBasis: CodexQuotaPercentBasis
    public var claudeMenuBarQuotaItems: [ClaudeMenuBarQuotaItem]
    public var claudeProxy: NetworkProxySettings
    public var visiblePanelModules: [PanelModule]
    public var panelModuleLayoutVersion: Int
    public var refreshIntervalMinutes: Int
    public var codexRefreshIntervalSeconds: Int
    public var monthlyTokenBudget: Int?
    public var monthlyCostBudgetUSD: Double?
    public var timeZoneIdentifier: String
    public var projectIDs: [String]
    public var apiKeyIDs: [String]
    public var modelIDs: [String]
    public var userIDs: [String]
    public var estimatedInputCostPerMillion: Double
    public var estimatedOutputCostPerMillion: Double
    public var launchAtLogin: Bool
    public var language: AppLanguage
    public var menuBarLayout: [MenuBarEntryLayout]
    public var deepseekMenuBarShowsQuota: Bool
    public var deepseekMenuBarDisplayStyle: MenuBarQuotaDisplayStyle

    public init(
        menuBarMetric: MenuBarMetric = .usedTokens,
        codexMenuBarMode: CodexMenuBarMode = .plan,
        codexMenuBarQuotaItems: [CodexMenuBarQuotaItem] = CodexMenuBarQuotaItem.defaults,
        codexMenuBarShowsQuotaLabels: Bool = true,
        codexMenuBarShowsLocalUsage: Bool = false,
        grokQuotaPercentBasis: CodexQuotaPercentBasis = .used,
        grokMenuBarShowsQuota: Bool = false,
        grokMenuBarDisplayStyle: MenuBarQuotaDisplayStyle = .detailed,
        antigravityMenuBarQuotaItems: [AntigravityMenuBarQuotaItem] = AntigravityMenuBarQuotaItem.defaults,
        claudeQuotaPercentBasis: CodexQuotaPercentBasis = .used,
        claudeMenuBarQuotaItems: [ClaudeMenuBarQuotaItem] = ClaudeMenuBarQuotaItem.defaults,
        claudeProxy: NetworkProxySettings = .init(),
        visiblePanelModules: [PanelModule] = PanelModule.defaults,
        panelModuleLayoutVersion: Int = 5,
        refreshIntervalMinutes: Int = 30,
        codexRefreshIntervalSeconds: Int = 300,
        monthlyTokenBudget: Int? = nil,
        monthlyCostBudgetUSD: Double? = nil,
        timeZoneIdentifier: String = TimeZone.current.identifier,
        projectIDs: [String] = [],
        apiKeyIDs: [String] = [],
        modelIDs: [String] = [],
        userIDs: [String] = [],
        estimatedInputCostPerMillion: Double = 0,
        estimatedOutputCostPerMillion: Double = 0,
        launchAtLogin: Bool = false,
        language: AppLanguage = .english,
        menuBarLayout: [MenuBarEntryLayout] = MenuBarEntryLayout.defaults,
        deepseekMenuBarShowsQuota: Bool = false,
        deepseekMenuBarDisplayStyle: MenuBarQuotaDisplayStyle = .detailed
    ) {
        self.menuBarMetric = menuBarMetric
        self.codexMenuBarMode = codexMenuBarMode
        self.codexMenuBarQuotaItems = CodexMenuBarQuotaItem.normalized(codexMenuBarQuotaItems)
        self.codexMenuBarShowsQuotaLabels = codexMenuBarShowsQuotaLabels
        self.codexMenuBarShowsLocalUsage = codexMenuBarShowsLocalUsage
        self.grokQuotaPercentBasis = grokQuotaPercentBasis
        self.grokMenuBarShowsQuota = grokMenuBarShowsQuota
        self.grokMenuBarDisplayStyle = grokMenuBarDisplayStyle
        self.antigravityMenuBarQuotaItems = AntigravityMenuBarQuotaItem.normalized(antigravityMenuBarQuotaItems)
        self.claudeQuotaPercentBasis = claudeQuotaPercentBasis
        self.claudeMenuBarQuotaItems = ClaudeMenuBarQuotaItem.normalized(claudeMenuBarQuotaItems)
        self.claudeProxy = claudeProxy
        self.visiblePanelModules = PanelModule.normalized(visiblePanelModules)
        self.panelModuleLayoutVersion = panelModuleLayoutVersion
        self.refreshIntervalMinutes = refreshIntervalMinutes
        self.codexRefreshIntervalSeconds = codexRefreshIntervalSeconds
        self.monthlyTokenBudget = monthlyTokenBudget
        self.monthlyCostBudgetUSD = monthlyCostBudgetUSD
        self.timeZoneIdentifier = timeZoneIdentifier
        self.projectIDs = projectIDs
        self.apiKeyIDs = apiKeyIDs
        self.modelIDs = modelIDs
        self.userIDs = userIDs
        self.estimatedInputCostPerMillion = estimatedInputCostPerMillion
        self.estimatedOutputCostPerMillion = estimatedOutputCostPerMillion
        self.launchAtLogin = launchAtLogin
        self.language = language
        self.menuBarLayout = MenuBarEntryLayout.normalized(menuBarLayout)
        self.deepseekMenuBarShowsQuota = deepseekMenuBarShowsQuota
        self.deepseekMenuBarDisplayStyle = deepseekMenuBarDisplayStyle
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    public var sanitized: AppSettings {
        var copy = self
        copy.refreshIntervalMinutes = max(5, min(copy.refreshIntervalMinutes, 24 * 60))
        copy.codexRefreshIntervalSeconds = max(30, min(copy.codexRefreshIntervalSeconds, 24 * 60 * 60))
        copy.codexMenuBarQuotaItems = CodexMenuBarQuotaItem.normalized(copy.codexMenuBarQuotaItems)
        copy.antigravityMenuBarQuotaItems = AntigravityMenuBarQuotaItem.normalized(copy.antigravityMenuBarQuotaItems)
        copy.claudeMenuBarQuotaItems = ClaudeMenuBarQuotaItem.normalized(copy.claudeMenuBarQuotaItems)
        copy.visiblePanelModules = PanelModule.normalized(copy.visiblePanelModules)
        copy.panelModuleLayoutVersion = max(5, copy.panelModuleLayoutVersion)
        copy.menuBarLayout = MenuBarEntryLayout.normalized(copy.menuBarLayout)
        copy.projectIDs = copy.projectIDs.cleanedIdentifiers()
        copy.apiKeyIDs = copy.apiKeyIDs.cleanedIdentifiers()
        copy.modelIDs = copy.modelIDs.cleanedIdentifiers()
        copy.userIDs = copy.userIDs.cleanedIdentifiers()
        copy.estimatedInputCostPerMillion = max(0, copy.estimatedInputCostPerMillion)
        copy.estimatedOutputCostPerMillion = max(0, copy.estimatedOutputCostPerMillion)
        if let tokenBudget = copy.monthlyTokenBudget {
            copy.monthlyTokenBudget = max(0, tokenBudget)
        }
        if let costBudget = copy.monthlyCostBudgetUSD {
            copy.monthlyCostBudgetUSD = max(0, costBudget)
        }
        return copy
    }

    enum CodingKeys: String, CodingKey {
        case menuBarMetric
        case codexMenuBarMode
        case codexMenuBarQuotaItems
        case codexMenuBarShowsQuotaLabels
        case codexMenuBarShowsLocalUsage
        case grokQuotaPercentBasis
        case grokMenuBarShowsQuota
        case grokMenuBarDisplayStyle
        case antigravityMenuBarQuotaItems
        case claudeQuotaPercentBasis
        case claudeMenuBarQuotaItems
        case claudeProxy
        case visiblePanelModules
        case panelModuleLayoutVersion
        case refreshIntervalMinutes
        case codexRefreshIntervalSeconds
        case monthlyTokenBudget
        case monthlyCostBudgetUSD
        case timeZoneIdentifier
        case projectIDs
        case apiKeyIDs
        case modelIDs
        case userIDs
        case estimatedInputCostPerMillion
        case estimatedOutputCostPerMillion
        case launchAtLogin
        case language
        case menuBarLayout
        case deepseekMenuBarShowsQuota
        case deepseekMenuBarDisplayStyle
    }

    private enum LegacyCodingKeys: String, CodingKey { case claudeMenuBarShowsQuota }


    private static func decodedMenuBarLayout(
        from container: KeyedDecodingContainer<CodingKeys>,
        showCodexLabels: Bool
    ) throws -> [MenuBarEntryLayout] {
        struct Stored: Decodable {
            var entry: MenuBarEntry
            var showsLogo: Bool?
            var showsWindowLabel: Bool?
        }
        guard let stored = try container.decodeIfPresent([Stored].self, forKey: .menuBarLayout) else {
            return MenuBarEntryLayout.defaults.map { item in
                var copy = item
                if item.entry.providerGroup == "codex" {
                    copy.showsWindowLabel = showCodexLabels
                }
                return copy
            }
        }
        return stored.map { item in
            var layout = MenuBarEntryLayout(entry: item.entry, showsLogo: item.showsLogo ?? false)
            if let showsWindowLabel = item.showsWindowLabel {
                layout.showsWindowLabel = showsWindowLabel
            } else if item.entry.providerGroup == "codex" {
                layout.showsWindowLabel = showCodexLabels
            }
            return layout
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        let claudeBasis = try container.decodeIfPresent(CodexQuotaPercentBasis.self, forKey: .claudeQuotaPercentBasis) ?? .used
        let claudeItems: [ClaudeMenuBarQuotaItem]
        if let storedItems = try container.decodeIfPresent([ClaudeMenuBarQuotaItem].self, forKey: .claudeMenuBarQuotaItems) {
            claudeItems = storedItems
        } else {
            let wasEnabled = try legacy.decodeIfPresent(Bool.self, forKey: .claudeMenuBarShowsQuota) ?? false
            claudeItems = ClaudeMenuBarQuotaItem.supportedKeys.map {
                ClaudeMenuBarQuotaItem(key: $0, basis: claudeBasis, isEnabled: wasEnabled)
            }
        }
        let storedLayoutVersion = try container.decodeIfPresent(Int.self, forKey: .panelModuleLayoutVersion) ?? 0
        var visiblePanelModules = try container.decodeIfPresent([PanelModule].self, forKey: .visiblePanelModules)
            ?? PanelModule.defaults
        if storedLayoutVersion < 1, !visiblePanelModules.contains(.yearlyTrend) {
            let insertionIndex = visiblePanelModules.firstIndex(of: .trend).map { $0 + 1 }
                ?? visiblePanelModules.endIndex
            visiblePanelModules.insert(.yearlyTrend, at: insertionIndex)
        }
        if storedLayoutVersion < 2, !visiblePanelModules.contains(.claudeQuota),
           let index = visiblePanelModules.firstIndex(of: .codexQuota) ?? visiblePanelModules.firstIndex(of: .grokQuota) {
            visiblePanelModules.insert(.claudeQuota, at: index + 1)
        }
        if storedLayoutVersion < 3, !visiblePanelModules.contains(.antigravityQuota),
           let index = visiblePanelModules.lastIndex(where: { [.codexQuota, .claudeQuota, .grokQuota].contains($0) }) {
            visiblePanelModules.insert(.antigravityQuota, at: index + 1)
        }
        if storedLayoutVersion < 4 {
            let modulesBeforeDeepSeek = PanelModule.allCases.filter { $0 != .deepseekQuota }
            if PanelModule.normalized(visiblePanelModules) == modulesBeforeDeepSeek {
                visiblePanelModules = PanelModule.defaults
            }
        }
        if storedLayoutVersion < 5, !visiblePanelModules.contains(.deepseekQuota),
           let index = visiblePanelModules.lastIndex(where: { [.codexQuota, .claudeQuota, .grokQuota, .antigravityQuota].contains($0) }) {
            visiblePanelModules.insert(.deepseekQuota, at: index + 1)
        }

        let showCodexLabels = try container.decodeIfPresent(Bool.self, forKey: .codexMenuBarShowsQuotaLabels) ?? true
        let menuBarLayout = try Self.decodedMenuBarLayout(from: container, showCodexLabels: showCodexLabels)

        self.init(
            menuBarMetric: try container.decodeIfPresent(MenuBarMetric.self, forKey: .menuBarMetric) ?? .usedTokens,
            codexMenuBarMode: try container.decodeIfPresent(CodexMenuBarMode.self, forKey: .codexMenuBarMode) ?? .plan,
            codexMenuBarQuotaItems: try container.decodeIfPresent([CodexMenuBarQuotaItem].self, forKey: .codexMenuBarQuotaItems) ?? CodexMenuBarQuotaItem.defaults,
            codexMenuBarShowsQuotaLabels: try container.decodeIfPresent(Bool.self, forKey: .codexMenuBarShowsQuotaLabels) ?? true,
            codexMenuBarShowsLocalUsage: try container.decodeIfPresent(Bool.self, forKey: .codexMenuBarShowsLocalUsage) ?? false,
            grokQuotaPercentBasis: try container.decodeIfPresent(CodexQuotaPercentBasis.self, forKey: .grokQuotaPercentBasis) ?? .used,
            grokMenuBarShowsQuota: try container.decodeIfPresent(Bool.self, forKey: .grokMenuBarShowsQuota) ?? false,
            grokMenuBarDisplayStyle: try container.decodeIfPresent(MenuBarQuotaDisplayStyle.self, forKey: .grokMenuBarDisplayStyle) ?? .detailed,
            antigravityMenuBarQuotaItems: try container.decodeIfPresent([AntigravityMenuBarQuotaItem].self, forKey: .antigravityMenuBarQuotaItems) ?? AntigravityMenuBarQuotaItem.defaults,
            claudeQuotaPercentBasis: claudeBasis,
            claudeMenuBarQuotaItems: claudeItems,
            claudeProxy: try container.decodeIfPresent(NetworkProxySettings.self, forKey: .claudeProxy) ?? .init(),
            visiblePanelModules: visiblePanelModules,
            panelModuleLayoutVersion: max(5, storedLayoutVersion),
            refreshIntervalMinutes: try container.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes) ?? 30,
            codexRefreshIntervalSeconds: try container.decodeIfPresent(Int.self, forKey: .codexRefreshIntervalSeconds) ?? 300,
            monthlyTokenBudget: try container.decodeIfPresent(Int.self, forKey: .monthlyTokenBudget),
            monthlyCostBudgetUSD: try container.decodeIfPresent(Double.self, forKey: .monthlyCostBudgetUSD),
            timeZoneIdentifier: try container.decodeIfPresent(String.self, forKey: .timeZoneIdentifier) ?? TimeZone.current.identifier,
            projectIDs: try container.decodeIfPresent([String].self, forKey: .projectIDs) ?? [],
            apiKeyIDs: try container.decodeIfPresent([String].self, forKey: .apiKeyIDs) ?? [],
            modelIDs: try container.decodeIfPresent([String].self, forKey: .modelIDs) ?? [],
            userIDs: try container.decodeIfPresent([String].self, forKey: .userIDs) ?? [],
            estimatedInputCostPerMillion: try container.decodeIfPresent(Double.self, forKey: .estimatedInputCostPerMillion) ?? 0,
            estimatedOutputCostPerMillion: try container.decodeIfPresent(Double.self, forKey: .estimatedOutputCostPerMillion) ?? 0,
            launchAtLogin: try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false,
            language: try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .english,
            menuBarLayout: menuBarLayout,
            deepseekMenuBarShowsQuota: try container.decodeIfPresent(Bool.self, forKey: .deepseekMenuBarShowsQuota) ?? false,
            deepseekMenuBarDisplayStyle: try container.decodeIfPresent(MenuBarQuotaDisplayStyle.self, forKey: .deepseekMenuBarDisplayStyle) ?? .detailed
        )
    }
}

private extension Array where Element == String {
    func cleanedIdentifiers() -> [String] {
        map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

public struct AppSettingsStore {
    public let fileURL: URL
    private let legacyKey: String
    private let userDefaults: UserDefaults

    public init(
        fileURL: URL? = nil,
        legacyKey: String = "com.agentbar.settings.v1",
        userDefaults: UserDefaults = .standard
    ) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser
            self.fileURL = support
                .appendingPathComponent("AgentBar", isDirectory: true)
                .appendingPathComponent("settings.json")
        }
        self.legacyKey = legacyKey
        self.userDefaults = userDefaults
    }

    public func load() -> AppSettings {
        if let data = try? Data(contentsOf: fileURL),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data).sanitized {
            return settings
        }

        if let data = userDefaults.data(forKey: legacyKey),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data).sanitized {
            try? save(settings)
            return settings
        }

        return AppSettings()
    }

    public func save(_ settings: AppSettings) throws {
        try settings.claudeProxy.validate()
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings.sanitized)
        try data.write(to: fileURL, options: .atomic)
    }
}
