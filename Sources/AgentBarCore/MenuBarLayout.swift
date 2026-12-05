import Foundation

public enum MenuBarEntry: String, Codable, CaseIterable, Identifiable, Sendable {
    case codexFiveHour
    case codexSevenDay
    case claudeFiveHour
    case claudeSevenDay
    case grok
    case antigravityFiveHour
    case antigravityWeekly
    case deepseek
    case localUsage

    public var id: String { rawValue }

    /// Entries that share a group stay together with a space. A different group starts after a dot.
    public var providerGroup: String? {
        switch self {
        case .codexFiveHour, .codexSevenDay:
            return "codex"
        case .claudeFiveHour, .claudeSevenDay:
            return "claude"
        case .grok:
            return "grok"
        case .antigravityFiveHour, .antigravityWeekly:
            return "antigravity"
        case .deepseek:
            return "deepseek"
        case .localUsage:
            return nil
        }
    }

    public var windowLabel: String? {
        switch self {
        case .codexFiveHour, .claudeFiveHour, .antigravityFiveHour:
            return "5h"
        case .codexSevenDay, .claudeSevenDay, .antigravityWeekly:
            return "7d"
        case .grok, .deepseek, .localUsage:
            return nil
        }
    }

    /// The 7d window that stays attached to this 5h entry.
    public var mergedCompanion: MenuBarEntry? {
        switch self {
        case .codexFiveHour: return .codexSevenDay
        case .claudeFiveHour: return .claudeSevenDay
        case .antigravityFiveHour: return .antigravityWeekly
        case .codexSevenDay, .claudeSevenDay, .grok, .antigravityWeekly, .deepseek, .localUsage:
            return nil
        }
    }

    public var isMergedSecondary: Bool {
        switch self {
        case .codexSevenDay, .claudeSevenDay, .antigravityWeekly:
            return true
        case .codexFiveHour, .claudeFiveHour, .grok, .antigravityFiveHour, .deepseek, .localUsage:
            return false
        }
    }
}

public struct MenuBarEntryLayout: Codable, Equatable, Identifiable, Sendable {
    public var id: MenuBarEntry { entry }
    public var entry: MenuBarEntry
    public var showsLogo: Bool
    public var showsWindowLabel: Bool

    public init(entry: MenuBarEntry, showsLogo: Bool = false, showsWindowLabel: Bool = true) {
        self.entry = entry
        self.showsLogo = showsLogo
        self.showsWindowLabel = showsWindowLabel
    }

    private enum CodingKeys: String, CodingKey {
        case entry, showsLogo, showsWindowLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entry = try container.decode(MenuBarEntry.self, forKey: .entry)
        showsLogo = try container.decodeIfPresent(Bool.self, forKey: .showsLogo) ?? false
        showsWindowLabel = try container.decodeIfPresent(Bool.self, forKey: .showsWindowLabel) ?? true
    }

    public static let defaults: [MenuBarEntryLayout] = MenuBarEntry.allCases.map { MenuBarEntryLayout(entry: $0) }

    public static func normalized(_ layouts: [MenuBarEntryLayout]) -> [MenuBarEntryLayout] {
        var seen = Set<MenuBarEntry>()
        var result: [MenuBarEntryLayout] = []
        for layout in layouts where seen.insert(layout.entry).inserted {
            var item = layout
            if item.entry.providerGroup == nil {
                item.showsLogo = false
            }
            result.append(item)
        }
        for entry in MenuBarEntry.allCases where !seen.contains(entry) {
            result.append(MenuBarEntryLayout(entry: entry))
        }
        return paired(result)
    }

    /// 5h and 7d stay together, in that order, at the 5h entry's position.
    private static func paired(_ items: [MenuBarEntryLayout]) -> [MenuBarEntryLayout] {
        let byEntry = Dictionary(uniqueKeysWithValues: items.map { ($0.entry, $0) })
        var result: [MenuBarEntryLayout] = []
        for item in items where !item.entry.isMergedSecondary {
            var primary = item
            guard let companion = item.entry.mergedCompanion, var secondary = byEntry[companion] else {
                result.append(primary)
                continue
            }
            if secondary.showsLogo {
                primary.showsLogo = true
            }
            secondary.showsLogo = false
            result.append(primary)
            result.append(secondary)
        }
        return result
    }
}

public struct MenuBarPiece: Equatable, Sendable, Identifiable {
    public var id: MenuBarEntry
    public var text: String
    public var showsLogo: Bool
    public var providerGroup: String?
    public var startsGroup: Bool
}

public enum MenuBarLayoutPresentation {
    public static func pieces(_ items: [(entry: MenuBarEntry, text: String, showsLogo: Bool)]) -> [MenuBarPiece] {
        var pieces: [MenuBarPiece] = []
        for item in items where !item.text.isEmpty {
            let group = item.entry.providerGroup
            let startsGroup = pieces.isEmpty || pieces.last?.providerGroup != group || group == nil
            pieces.append(MenuBarPiece(
                id: item.entry,
                text: item.text,
                showsLogo: item.showsLogo && group != nil,
                providerGroup: group,
                startsGroup: startsGroup
            ))
        }
        return pieces
    }

    public static func title(_ pieces: [MenuBarPiece]) -> String {
        var result = ""
        for (index, piece) in pieces.enumerated() {
            if index > 0 {
                result += piece.startsGroup ? " · " : " "
            }
            result += piece.text
        }
        return result
    }

    public static func moved(_ layouts: [MenuBarEntryLayout], from start: Int, to target: Int) -> [MenuBarEntryLayout] {
        var items = MenuBarEntryLayout.normalized(layouts)
        guard items.indices.contains(start), items.indices.contains(target), start != target else { return items }
        let item = items.remove(at: start)
        items.insert(item, at: target)
        return items
    }
}
