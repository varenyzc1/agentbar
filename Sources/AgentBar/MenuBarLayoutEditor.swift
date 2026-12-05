import AgentBarCore
import SwiftUI

struct MenuBarLayoutEditor: View {
    @ObservedObject var model: AgentBarModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var draggedEntry: MenuBarEntry?
    @State private var draggedStartIndex: Int?
    @State private var draggedTargetIndex: Int?
    @State private var dragTranslation: CGFloat = 0
    @State private var chipWidths: [MenuBarEntry: CGFloat] = [:]

    private let dragHysteresis: CGFloat = 0.45

    private var copy: AgentBarCopy { AgentBarCopy(language: model.settings.language) }
    private var layouts: [MenuBarEntryLayout] { MenuBarEntryLayout.normalized(model.settings.menuBarLayout) }
    private var pieces: [MenuBarPiece] { model.menuBarPieces(includePlaceholders: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            preview
            selectionList
        }
        .agentBarPrimaryText()
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(copy.menuBarPreview)
                .font(.caption2.weight(.semibold))
                .agentBarSecondaryText()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if pieces.isEmpty {
                        Text("--")
                            .font(.caption.monospacedDigit())
                            .agentBarSecondaryText()
                            .frame(minHeight: 28)
                    } else {
                        ForEach(pieces) { piece in
                            previewChip(piece)
                                .offset(x: previewOffset(for: piece.id))
                                .zIndex(draggedEntry == piece.id ? 2 : 0)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(AgentBarStyle.fieldBackground(colorScheme), in: RoundedRectangle(cornerRadius: 10, style: .circular))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .onPreferenceChange(ChipWidthPreference.self) { chipWidths = $0 }
        }
    }

    private func previewChip(_ piece: MenuBarPiece) -> some View {
        HStack(spacing: 4) {
            if piece.showsLogo, let provider = AgentBarQuotaProvider(menuBarGroup: piece.providerGroup) {
                QuotaProviderLogo(provider: provider, side: 12)
            }
            Text(copy.menuBarEntryTitle(piece.id))
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if let reading = previewReading(piece), !reading.isEmpty {
                Text(reading)
                    .font(.caption.monospacedDigit())
                    .agentBarSecondaryText()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .fixedSize(horizontal: true, vertical: false)
        .agentBarPrimaryText()
        .background(AgentBarStyle.raisedBackground(colorScheme), in: Capsule())
        .overlay {
            Capsule().stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.6)
                .allowsHitTesting(false)
        }
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: ChipWidthPreference.self, value: [piece.id: geo.size.width + 6])
            }
        }
        .contentShape(Capsule())
        .highPriorityGesture(reorderGesture(for: piece.id))
        .help(copy.dragToReorder)
        .accessibilityLabel(piece.text)
    }

    private var selectionOrder: [MenuBarEntryLayout] {
        let byEntry = Dictionary(uniqueKeysWithValues: layouts.map { ($0.entry, $0) })
        let entries = MenuBarEntry.allCases.filter { !$0.isMergedSecondary && $0 != .localUsage }
        let ordered: [MenuBarEntry] = byEntry[.localUsage] == nil ? entries : [.localUsage] + entries
        return ordered.compactMap { byEntry[$0] }
    }

    private func previewReading(_ piece: MenuBarPiece) -> String? {
        let name = copy.menuBarEntryTitle(piece.id)
        var reading = piece.text.trimmingCharacters(in: .whitespaces)
        if reading.hasPrefix(name) {
            reading = String(reading.dropFirst(name.count)).trimmingCharacters(in: .whitespaces)
        }
        if let window = name.split(separator: " ").last.map(String.init), reading.hasPrefix(window) {
            reading = String(reading.dropFirst(window.count)).trimmingCharacters(in: .whitespaces)
        }
        return reading.isEmpty ? nil : reading
    }

    private var selectionList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(selectionOrder) { layout in
                selectionRow(layout)
            }
        }
    }

    private func selectionRow(_ layout: MenuBarEntryLayout) -> some View {
        let enabled = isEnabled(layout.entry)
        return HStack(spacing: 8) {
            Button { setEnabled(layout.entry, !enabled) } label: {
                AgentBarCheckbox(isOn: enabled)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.menuBarEntryTitle(layout.entry))

            Text(copy.menuBarEntryTitle(layout.entry))
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if enabled {
                entrySwitches(layout)
            }
            Spacer(minLength: 8)
            if enabled {
                controls(for: layout.entry)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 36)
        .background(AgentBarStyle.fieldBackground(colorScheme), in: RoundedRectangle(cornerRadius: 8, style: .circular))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .circular)
                .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .opacity(enabled ? 1 : 0.72)
    }

    @ViewBuilder
    private func entrySwitches(_ layout: MenuBarEntryLayout) -> some View {
        let provider = AgentBarQuotaProvider(menuBarGroup: layout.entry.providerGroup)
        let companion = layouts.first { $0.entry == layout.entry.mergedCompanion }
        if layout.entry.windowLabel != nil || companion != nil || provider != nil {
            HStack(spacing: 6) {
                if let window = layout.entry.windowLabel {
                    optionChip(window, isOn: layout.showsWindowLabel, help: copy.menuBarWindowLabelHelp) {
                        setShowsWindowLabel(layout.entry, !layout.showsWindowLabel)
                    }
                }
                if let companion, let window = companion.entry.windowLabel {
                    optionChip(window, isOn: companion.showsWindowLabel, help: copy.menuBarWindowLabelHelp) {
                        setShowsWindowLabel(companion.entry, !companion.showsWindowLabel)
                    }
                }
                if let provider {
                    optionChip(copy.menuBarLogo, provider: provider, isOn: layout.showsLogo, help: copy.menuBarLogoHelp) {
                        setShowsLogo(layout.entry, !layout.showsLogo)
                    }
                }
            }
        }
    }

    private func optionChip(
        _ title: String,
        provider: AgentBarQuotaProvider? = nil,
        isOn: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let provider {
                    chipLogo(provider)
                }
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? Color.white : AgentBarStyle.secondaryText(colorScheme))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background {
                Capsule().fill(isOn ? AgentBarStyle.selectionFill(colorScheme) : AgentBarStyle.raisedBackground(colorScheme))
            }
            .overlay {
                Capsule()
                    .strokeBorder(isOn ? Color.clear : AgentBarStyle.stroke(colorScheme), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityHint(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func chipLogo(_ provider: AgentBarQuotaProvider) -> some View {
        if let image = QuotaProviderLogo.menuBarImage(for: provider) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func controls(for entry: MenuBarEntry) -> some View {
        switch entry {
        case .codexFiveHour, .codexSevenDay:
            basisAndStyle(basis: codexWindowBasis, style: codexWindowStyle)
        case .claudeFiveHour, .claudeSevenDay:
            basisAndStyle(basis: claudeWindowBasis, style: claudeWindowStyle)
        case .grok:
            basisAndStyle(basis: grokBasis, style: grokStyle)
        case .antigravityFiveHour, .antigravityWeekly:
            basisAndStyle(basis: antigravityWindowBasis, style: antigravityWindowStyle)
        case .deepseek:
            AgentBarSegmentedPicker(options: MenuBarQuotaDisplayStyle.allCases, selection: deepseekStyle, title: copy.quotaDisplayStyleTitle)
                .frame(width: 112)
        case .localUsage:
            AgentBarSegmentedPicker(options: MenuBarMetric.allCases, selection: metricBinding, title: copy.metricTitle)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func basisAndStyle(basis: Binding<CodexQuotaPercentBasis>, style: Binding<MenuBarQuotaDisplayStyle>) -> some View {
        HStack(spacing: 6) {
            AgentBarSegmentedPicker(options: CodexQuotaPercentBasis.allCases, selection: basis, title: copy.quotaBasisTitle)
                .frame(width: 108)
            AgentBarSegmentedPicker(options: MenuBarQuotaDisplayStyle.allCases, selection: style, title: copy.quotaDisplayStyleTitle)
                .frame(width: 108)
        }
    }

    private func reorderGesture(for entry: MenuBarEntry) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let items = pieces
                guard let currentIndex = items.firstIndex(where: { $0.id == entry }) else { return }
                if draggedEntry != entry {
                    draggedEntry = entry
                    draggedStartIndex = currentIndex
                    draggedTargetIndex = currentIndex
                }
                dragTranslation = value.translation.width
                guard let startIndex = draggedStartIndex, let currentTarget = draggedTargetIndex else { return }
                let target = targetIndex(start: startIndex, current: currentTarget, translation: value.translation.width, count: items.count)
                if target != draggedTargetIndex {
                    draggedTargetIndex = target
                }
            }
            .onEnded { _ in
                if let entry = draggedEntry, let target = draggedTargetIndex {
                    model.settings.menuBarLayout = reordered(layouts, moving: entry, toVisibleIndex: target)
                    model.persistSettings()
                }
                draggedEntry = nil
                draggedStartIndex = nil
                draggedTargetIndex = nil
                dragTranslation = 0
            }
    }

    private func previewOffset(for entry: MenuBarEntry) -> CGFloat {
        guard let draggedEntry,
              let startIndex = draggedStartIndex,
              let targetIndex = draggedTargetIndex,
              let currentIndex = pieces.firstIndex(where: { $0.id == entry }) else { return 0 }
        if entry == draggedEntry { return dragTranslation }
        let shift = width(at: startIndex)
        if targetIndex > startIndex, currentIndex > startIndex, currentIndex <= targetIndex { return -shift }
        if targetIndex < startIndex, currentIndex >= targetIndex, currentIndex < startIndex { return shift }
        return 0
    }

    private func width(at index: Int) -> CGFloat {
        guard pieces.indices.contains(index) else { return 80 }
        return max(chipWidths[pieces[index].id] ?? 80, 36)
    }

    private func targetIndex(start: Int, current: Int, translation: CGFloat, count: Int) -> Int {
        guard count > 0 else { return current }
        var target = min(max(current, 0), count - 1)
        let distance = translation / width(at: start)
        while target < count - 1, distance > CGFloat(target - start) + dragHysteresis {
            target += 1
        }
        while target > 0, distance < CGFloat(target - start) - dragHysteresis {
            target -= 1
        }
        return min(max(target, 0), count - 1)
    }

    private func reordered(_ layouts: [MenuBarEntryLayout], moving entry: MenuBarEntry, toVisibleIndex target: Int) -> [MenuBarEntryLayout] {
        var visible = pieces.map(\.id)
        guard let from = visible.firstIndex(of: entry), visible.indices.contains(target), from != target else { return layouts }
        let moved = visible.remove(at: from)
        visible.insert(moved, at: target)
        var items = layouts
        let slots = items.indices.filter { visible.contains(items[$0].entry) || items[$0].entry == entry }
        let byEntry = Dictionary(uniqueKeysWithValues: layouts.map { ($0.entry, $0) })
        for (slot, entry) in zip(slots, visible) {
            if let layout = byEntry[entry] {
                items[slot] = layout
            }
        }
        return MenuBarEntryLayout.normalized(items)
    }

    private var metricBinding: Binding<MenuBarMetric> {
        Binding(get: { model.settings.menuBarMetric }, set: { value in
            model.settings.menuBarMetric = value
            model.persistSettings()
        })
    }

    private var grokBasis: Binding<CodexQuotaPercentBasis> {
        Binding(get: { model.settings.grokQuotaPercentBasis }, set: { value in
            model.settings.grokQuotaPercentBasis = value
            model.persistSettings()
        })
    }

    private var grokStyle: Binding<MenuBarQuotaDisplayStyle> {
        Binding(get: { model.settings.grokMenuBarDisplayStyle }, set: { value in
            model.settings.grokMenuBarDisplayStyle = value
            model.persistSettings()
        })
    }

    private var deepseekStyle: Binding<MenuBarQuotaDisplayStyle> {
        Binding(get: { model.settings.deepseekMenuBarDisplayStyle }, set: { value in
            model.settings.deepseekMenuBarDisplayStyle = value
            model.persistSettings()
        })
    }

    private var codexWindowBasis: Binding<CodexQuotaPercentBasis> {
        Binding(get: { codexItem(.fiveHour).basis }, set: { value in updateCodexPair { $0.basis = value } })
    }

    private var codexWindowStyle: Binding<MenuBarQuotaDisplayStyle> {
        Binding(get: { codexItem(.fiveHour).displayStyle }, set: { value in updateCodexPair { $0.displayStyle = value } })
    }

    private var claudeWindowBasis: Binding<CodexQuotaPercentBasis> {
        Binding(get: { claudeItem(.fiveHour).basis }, set: { value in updateClaudePair { $0.basis = value } })
    }

    private var claudeWindowStyle: Binding<MenuBarQuotaDisplayStyle> {
        Binding(get: { claudeItem(.fiveHour).displayStyle }, set: { value in updateClaudePair { $0.displayStyle = value } })
    }

    private var antigravityWindowBasis: Binding<CodexQuotaPercentBasis> {
        Binding(get: { antigravityItem(.fiveHour).basis }, set: { value in updateAntigravityPair { $0.basis = value } })
    }

    private var antigravityWindowStyle: Binding<MenuBarQuotaDisplayStyle> {
        Binding(get: { antigravityItem(.fiveHour).displayStyle }, set: { value in updateAntigravityPair { $0.displayStyle = value } })
    }

    private func isEnabled(_ entry: MenuBarEntry) -> Bool {
        switch entry {
        case .codexFiveHour, .codexSevenDay:
            return codexItem(.fiveHour).isEnabled || codexItem(.sevenDay).isEnabled
        case .claudeFiveHour, .claudeSevenDay:
            return claudeItem(.fiveHour).isEnabled || claudeItem(.sevenDay).isEnabled
        case .grok:
            return model.settings.grokMenuBarShowsQuota
        case .antigravityFiveHour, .antigravityWeekly:
            return antigravityItem(.fiveHour).isEnabled || antigravityItem(.weekly).isEnabled
        case .deepseek:
            return model.settings.deepseekMenuBarShowsQuota
        case .localUsage:
            return model.settings.codexMenuBarShowsLocalUsage
        }
    }

    private func setEnabled(_ entry: MenuBarEntry, _ enabled: Bool) {
        switch entry {
        case .codexFiveHour, .codexSevenDay:
            updateCodexPair { $0.isEnabled = enabled }
        case .claudeFiveHour, .claudeSevenDay:
            updateClaudePair { $0.isEnabled = enabled }
            if enabled { Task { await model.refreshClaudeQuotaLocally() } }
        case .grok:
            model.settings.grokMenuBarShowsQuota = enabled
            model.persistSettings()
            if enabled { Task { await model.refreshGrokQuotaNow() } }
        case .antigravityFiveHour, .antigravityWeekly:
            updateAntigravityPair { $0.isEnabled = enabled }
        case .deepseek:
            model.settings.deepseekMenuBarShowsQuota = enabled
            model.persistSettings()
            if enabled { Task { await model.refreshDeepSeekBalance(force: true) } }
        case .localUsage:
            model.settings.codexMenuBarShowsLocalUsage = enabled
            model.persistSettings()
        }
    }

    private func setShowsLogo(_ entry: MenuBarEntry, _ showsLogo: Bool) {
        updateLayout(entry) { $0.showsLogo = showsLogo }
    }

    private func setShowsWindowLabel(_ entry: MenuBarEntry, _ showsWindowLabel: Bool) {
        updateLayout(entry) { $0.showsWindowLabel = showsWindowLabel }
    }

    private func updateLayout(_ entry: MenuBarEntry, _ change: (inout MenuBarEntryLayout) -> Void) {
        var items = layouts
        guard let index = items.firstIndex(where: { $0.entry == entry }) else { return }
        change(&items[index])
        model.settings.menuBarLayout = items
        model.persistSettings()
    }

    private func codexItem(_ key: CodexQuotaKey) -> CodexMenuBarQuotaItem {
        model.settings.codexMenuBarQuotaItems.first { $0.key == key } ?? CodexMenuBarQuotaItem(key: key)
    }

    private func claudeItem(_ key: ClaudeQuotaKey) -> ClaudeMenuBarQuotaItem {
        model.settings.claudeMenuBarQuotaItems.first { $0.key == key } ?? ClaudeMenuBarQuotaItem(key: key)
    }

    private func antigravityItem(_ key: AntigravityQuotaWindow) -> AntigravityMenuBarQuotaItem {
        model.settings.antigravityMenuBarQuotaItems.first { $0.key == key } ?? AntigravityMenuBarQuotaItem(key: key)
    }

    private func updateCodexPair(_ change: (inout CodexMenuBarQuotaItem) -> Void) {
        var items = CodexMenuBarQuotaItem.normalized(model.settings.codexMenuBarQuotaItems)
        for index in items.indices { change(&items[index]) }
        model.settings.codexMenuBarQuotaItems = items
        model.persistSettings()
    }

    private func updateClaudePair(_ change: (inout ClaudeMenuBarQuotaItem) -> Void) {
        var items = ClaudeMenuBarQuotaItem.normalized(model.settings.claudeMenuBarQuotaItems)
        for index in items.indices { change(&items[index]) }
        model.settings.claudeMenuBarQuotaItems = items
        model.persistSettings()
    }

    private func updateAntigravityPair(_ change: (inout AntigravityMenuBarQuotaItem) -> Void) {
        var items = AntigravityMenuBarQuotaItem.normalized(model.settings.antigravityMenuBarQuotaItems)
        let wasEnabled = items.contains { $0.isEnabled }
        for index in items.indices { change(&items[index]) }
        model.settings.antigravityMenuBarQuotaItems = items
        model.persistSettings()
        if !wasEnabled, items.contains(where: \.isEnabled) {
            Task { await model.refreshAntigravityQuota(force: true) }
        }
    }
}

private struct ChipWidthPreference: PreferenceKey {
    static var defaultValue: [MenuBarEntry: CGFloat] = [:]

    static func reduce(value: inout [MenuBarEntry: CGFloat], nextValue: () -> [MenuBarEntry: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

extension AgentBarQuotaProvider {
    init?(menuBarGroup: String?) {
        switch menuBarGroup {
        case "codex": self = .codex
        case "claude": self = .claude
        case "grok": self = .grok
        case "antigravity": self = .antigravity
        case "deepseek": self = .deepseek
        default: return nil
        }
    }
}
