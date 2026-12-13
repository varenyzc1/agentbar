import AgentBarCore
import AppKit
import SwiftUI

@MainActor
private final class SettingsWindowManager {
    static let shared = SettingsWindowManager()
    private var window: NSWindow?

    @discardableResult
    func show(model: AgentBarModel) -> NSWindow {
        if let window, window.isVisible {
            window.title = AgentBarCopy(language: model.settings.language).settingsWindowTitle
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return window
        }

        let copy = AgentBarCopy(language: model.settings.language)
        let hostingView = NSHostingView(rootView: SettingsView(model: model))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.initialSize),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered,
                              defer: false)
        window.title = copy.settingsWindowTitle
        window.contentMinSize = SettingsView.minimumSize
        window.contentView = hostingView
        window.center()
        window.isReleasedWhenClosed = false
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return window
    }
}

struct MenuBarLabelView: View {
    @ObservedObject var model: AgentBarModel
    var layouts: [MenuBarEntryLayout]? = nil

    var body: some View {
        let pieces = model.menuBarPieces(layouts: layouts)
        label(for: pieces)
            .fixedSize(horizontal: true, vertical: true)
            .help(model.menuBarTooltip)
    }

    @ViewBuilder
    private func label(for pieces: [MenuBarPiece]) -> some View {
        if pieces.contains(where: \.showsLogo), let image = MenuBarStatusImage.render(pieces) {
            Image(nsImage: image)
                .interpolation(.high)
                .renderingMode(.template)
                .accessibilityLabel(MenuBarLayoutPresentation.title(pieces))
        } else {
            HStack(spacing: 4) {
                Image(systemName: "chart.bar.xaxis")
                    .symbolRenderingMode(.monochrome)
                if pieces.isEmpty {
                    if !model.menuBarTitle.isEmpty {
                        Text(model.menuBarTitle)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                } else {
                    menuBarLine(pieces)
                }
            }
        }
    }

    private func menuBarLine(_ pieces: [MenuBarPiece]) -> Text {
        pieces.enumerated().reduce(Text("")) { line, item in
            let (index, piece) = item
            let separator = index == 0 ? Text("") : Text(piece.startsGroup ? " · " : " ")
            return line + separator + Text(piece.text)
        }
        .monospacedDigit()
    }
}

private enum MenuBarStatusImage {
    static func render(_ pieces: [MenuBarPiece]) -> NSImage? {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let line = NSMutableAttributedString()
        var drewLogo = false

        if let symbol = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)) {
            symbol.isTemplate = false
            append(symbol, to: line, font: font, side: symbol.size.height)
            appendGap(4, to: line)
        }

        for (index, piece) in pieces.enumerated() {
            if index > 0 {
                line.append(NSAttributedString(string: piece.startsGroup ? " · " : " ", attributes: attributes))
            }
            if piece.showsLogo, let logo = logoImage(for: piece) {
                append(logo, to: line, font: font, side: 12)
                line.append(NSAttributedString(string: " ", attributes: attributes))
                drewLogo = true
            }
            line.append(NSAttributedString(string: piece.text, attributes: attributes))
        }
        guard drewLogo, line.length > 0 else { return nil }

        let bounds = line.boundingRect(
            with: NSSize(width: 4000, height: 80),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let size = NSSize(width: ceil(bounds.width) + 2, height: ceil(bounds.height) + 2)
        guard size.width > 1, size.height > 1 else { return nil }
        let image = NSImage(size: size, flipped: false) { _ in
            line.draw(
                with: NSRect(x: 1, y: 1, width: bounds.width, height: bounds.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func logoImage(for piece: MenuBarPiece) -> NSImage? {
        guard let provider = AgentBarQuotaProvider(menuBarGroup: piece.providerGroup) else { return nil }
        return QuotaProviderLogo.sourceImage(for: provider)
    }

    private static func append(_ source: NSImage, to line: NSMutableAttributedString, font: NSFont, side: CGFloat) {
        let icon = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            source.draw(in: rect, from: NSRect(origin: .zero, size: source.size), operation: .sourceOver, fraction: 1)
            return true
        }
        let attachment = NSTextAttachment()
        attachment.image = icon
        let y = (font.capHeight - side) / 2
        attachment.bounds = CGRect(x: 0, y: y, width: side, height: side)
        line.append(NSAttributedString(attachment: attachment))
    }

    private static func appendGap(_ width: CGFloat, to line: NSMutableAttributedString) {
        let gap = NSTextAttachment()
        gap.image = NSImage(size: NSSize(width: width, height: 1))
        gap.bounds = CGRect(x: 0, y: 0, width: width, height: 1)
        line.append(NSAttributedString(attachment: gap))
    }
}

struct MenuBarPanelView: View {
    @ObservedObject var model: AgentBarModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var openingAnimationID = 0
    @State private var showsUsageRangeControl = false
    @State private var selectedUsageRange: UsagePanelRange = .today
    @State private var usageDetailsMode: UsageDetailsMode = .models
    @State private var topModelLimit: TopModelLimit = .three
    @State private var customStartDate = Date().addingTimeInterval(-29 * 86_400)
    @State private var customEndDate = Date()
    @State private var hoveredUsageChartModule: PanelModule?

    @State private var expandedProvider: AgentBarQuotaProvider?
    @State private var expandedUsageSections: Set<PanelModule> = []
    @State private var measuredContentHeight: CGFloat = 120

    private static let panelWidth: CGFloat = 420
    private static let panelPadding: CGFloat = 16

    private var copy: AgentBarCopy {
        AgentBarCopy(language: model.settings.language)
    }

    var body: some View {
        let usageWindow = selectedUsageWindow
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, Self.panelPadding)
                .padding(.top, 12)
                .padding(.bottom, 11)

            ScrollView(.vertical) {
                panelContent(usageWindow: usageWindow)
                    .padding(.horizontal, Self.panelPadding)
                    .fixedSize(horizontal: false, vertical: true)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: PanelContentHeight.self, value: proxy.size.height)
                        }
                    }
                    .background {
                        CompactVerticalScroller().allowsHitTesting(false)
                    }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .frame(height: min(max(measuredContentHeight, 1), max(120, panelMaxHeight - 105)))
            .onPreferenceChange(PanelContentHeight.self) { height in
                let next = ceil(height)
                guard next > 0, abs(next - measuredContentHeight) > 0.5 else { return }
                measuredContentHeight = next
            }

            footer
                .padding(.horizontal, Self.panelPadding)
                .padding(.top, 9)
                .padding(.bottom, 11)
        }
        .frame(width: Self.panelWidth, alignment: .top)
        .agentBarPrimaryText()
        .modifier(AgentBarWindowSurface())
        .background {
            PanelWindowOpeningObserver(onOpen: replayOpeningEffects).allowsHitTesting(false)
        }
        .onAppear(perform: model.popoverOpened)
    }

    private var panelMaxHeight: CGFloat {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
        let visibleHeight = screen?.visibleFrame.height ?? 760
        return max(420, visibleHeight - 72)
    }

    private struct PanelContentHeight: PreferenceKey {
        static let defaultValue: CGFloat = 0

        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = max(value, nextValue())
        }
    }

    private struct Section: Identifiable {
        enum Kind {
            case overview, quota, usage
        }

        let kind: Kind
        let id: PanelModule
        var modules: [PanelModule]

        static func group(_ modules: [PanelModule]) -> [Self] {
            var sections: [Self] = []
            for module in modules {
                let kind: Kind = module == .summary ? .overview : (AgentBarQuotaProvider(module: module) == nil ? .usage : .quota)
                if sections.last?.kind == kind {
                    sections[sections.count - 1].modules.append(module)
                } else {
                    sections.append(Self(kind: kind, id: module, modules: [module]))
                }
            }
            return sections
        }
    }

    private func panelContent(usageWindow: UsageWindowSnapshot) -> some View {
        let sections = Section.group(visiblePanelModules)
        return VStack(alignment: .leading, spacing: 0) {
            if showsUsageRangeControl {
                UsageRangeControlView(
                    selection: $selectedUsageRange,
                    customStartDate: $customStartDate,
                    customEndDate: $customEndDate,
                    language: model.settings.language
                )
                .padding(.bottom, 12)
            }

            if sections.isEmpty {
                noVisibleModulesCard
            } else {
                ForEach(sections) { section in
                    if section.id != sections.first?.id, section.kind != .quota {
                        Divider()
                    }
                    switch section.kind {
                    case .overview:
                        UsageWindowSummaryView(
                            window: usageWindow,
                            recentDays: recentThirtyDayUsage.suffix(7),
                            language: model.settings.language,
                            openingAnimationID: openingAnimationID
                        )
                    case .quota:
                        QuotaOverviewView(
                            model: model,
                            providers: section.modules.compactMap(AgentBarQuotaProvider.init(module:)),
                            expandedProvider: $expandedProvider,
                            detail: quotaDetail
                        )
                    case .usage:
                        usageSection(section, window: usageWindow)
                            .padding(.top, 8)
                            .zIndex(section.modules.contains(where: { $0 == hoveredUsageChartModule }) ? 100 : 0)
                    }
                }
            }
        }
    }

    private func usageSection(_ section: Section, window: UsageWindowSnapshot) -> some View {
        let isExpanded = expandedUsageSections.contains(section.id)
        let title = section.modules.count == 1 ? copy.panelModuleTitle(section.id) : copy.usageDetails
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.16)) {
                    if isExpanded {
                        expandedUsageSections.remove(section.id)
                    } else {
                        expandedUsageSections.insert(section.id)
                    }
                }
            } label: {
                HStack {
                    Text(title)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .agentBarSecondaryText()
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 21)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isExpanded ? .isSelected : [])

            if isExpanded {
                ForEach(section.modules) { module in
                    usageModule(module, window: window)
                        .zIndex(hoveredUsageChartModule == module ? 100 : 0)
                }
            }
        }
    }

    @ViewBuilder
    private func usageModule(_ module: PanelModule, window: UsageWindowSnapshot) -> some View {
        switch module {
        case .details:
            ModelUsageDetailsView(
                window: window,
                mode: $usageDetailsMode,
                topLimit: $topModelLimit,
                language: model.settings.language
            )
        case .trend:
            UsageThirtyDayBarChartView(
                days: recentThirtyDayUsage,
                language: model.settings.language,
                onHoverChange: { updateUsageChartHover(.trend, isHovering: $0) }
            )
        case .yearlyTrend:
            UsageYearlyBarChartView(
                months: currentYearMonthlyUsage,
                language: model.settings.language,
                onHoverChange: { updateUsageChartHover(.yearlyTrend, isHovering: $0) }
            )
        case .heatmap:
            UsageHeatmapView(
                days: model.usageSummary.heatmapDays,
                language: model.settings.language,
                animationID: openingAnimationID
            )
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func quotaDetail(_ provider: AgentBarQuotaProvider) -> some View {
        switch provider {
        case .codex:
            CodexQuotaCardView(
                state: model.quotaState,
                quotaItems: model.settings.sanitized.codexMenuBarQuotaItems,
                refreshFailureMessage: model.codexQuotaRefreshFailure,
                resetCreditsState: model.resetCreditsState,
                resetCreditsRefreshFailure: model.resetCreditsRefreshFailure,
                now: Date(),
                language: model.settings.language,
                onQueryResetCredits: {
                    Task { await model.refreshResetCredits() }
                }
            )
        case .claude:
            ClaudeQuotaCardView(
                state: model.claudeQuotaState,
                basis: model.settings.claudeQuotaPercentBasis,
                quotaItems: model.settings.sanitized.claudeMenuBarQuotaItems,
                refreshFailureMessage: model.claudeQuotaRefreshFailure,
                isRefreshing: model.isRefreshingClaudeQuota,
                language: model.settings.language,
                onRefresh: { Task { await model.queryClaudeQuotaOnline() } }
            )
        case .grok:
            GrokQuotaCardView(
                state: model.grokQuotaState,
                basis: model.settings.sanitized.grokQuotaPercentBasis,
                refreshFailureMessage: model.grokQuotaRefreshFailure,
                now: Date(),
                language: model.settings.language
            )
        case .antigravity:
            AntigravityQuotaCardView(state: model.antigravityQuotaState, language: model.settings.language)
        case .deepseek:
            DeepSeekBalanceCardView(state: model.deepseekBalanceState, language: model.settings.language)
        }
    }

    private var visiblePanelModules: [PanelModule] {
        model.settings.sanitized.visiblePanelModules
    }

    private func updateUsageChartHover(_ module: PanelModule, isHovering: Bool) {
        if isHovering {
            hoveredUsageChartModule = module
        } else if hoveredUsageChartModule == module {
            hoveredUsageChartModule = nil
        }
    }

    private var noVisibleModulesCard: some View {
        Text(copy.noVisibleModules)
            .font(.callout)
            .agentBarSecondaryText()
            .frame(maxWidth: .infinity, alignment: .leading)
            .agentBarCard()
    }

    private func replayOpeningEffects() {
        openingAnimationID += 1
    }

    private var selectedUsageWindow: UsageWindowSnapshot {
        let calendar = Calendar.agentBarCalendar(timeZone: model.settings.timeZone)
        let today = calendar.startOfDay(for: Date())
        if selectedUsageRange == .all {
            return UsageWindowSnapshot(
                range: selectedUsageRange,
                startDate: allUsageStartDate(calendar: calendar, fallback: today),
                endDate: today,
                days: model.usageSummary.dailyUsageDays,
                modelDays: model.usageSummary.dailyModelUsageDays,
                sourceDays: model.usageSummary.dailySourceUsageDays
            )
        }
        let range = selectedUsageRange.dateRange(
            today: today,
            calendar: calendar,
            customStart: customStartDate,
            customEnd: customEndDate
        )
        return UsageWindowSnapshot(
            range: selectedUsageRange,
            startDate: range.start,
            endDate: range.end,
            days: denseUsageDays(start: range.start, end: range.end, calendar: calendar),
            modelDays: filteredModelUsage(start: range.start, end: range.end, calendar: calendar),
            sourceDays: filteredSourceUsage(start: range.start, end: range.end, calendar: calendar)
        )
    }

    private func allUsageStartDate(calendar: Calendar, fallback: Date) -> Date {
        let firstDay = model.usageSummary.dailyUsageDays.first?.day
            ?? model.usageSummary.dailyModelUsageDays.first?.day
            ?? model.usageSummary.dailySourceUsageDays.first?.day
        guard let firstDay,
              let date = UsageAggregator.date(fromDayString: firstDay, timeZone: calendar.timeZone) else {
            return fallback
        }
        return date
    }

    private var recentThirtyDayUsage: [DailyUsage] {
        let calendar = Calendar.agentBarCalendar(timeZone: model.settings.timeZone)
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        return denseUsageDays(start: start, end: today, calendar: calendar)
    }

    private var currentYearMonthlyUsage: [DailyUsage] {
        UsageAggregator.monthlyUsageForYear(
            days: model.usageSummary.dailyUsageDays,
            containing: Date(),
            timeZone: model.settings.timeZone
        )
    }

    private func denseUsageDays(start: Date, end: Date, calendar: Calendar) -> [DailyUsage] {
        var byDay: [String: DailyUsage] = [:]
        for day in model.usageSummary.dailyUsageDays {
            byDay[day.day] = (byDay[day.day] ?? DailyUsage(day: day.day)).merging(day)
        }
        let dayCount = max(1, min(366, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1))
        return (0..<dayCount).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let key = UsageAggregator.dayString(for: date, timeZone: calendar.timeZone)
            return byDay[key] ?? DailyUsage(day: key)
        }
    }

    private func filteredModelUsage(start: Date, end: Date, calendar: Calendar) -> [DailyModelUsage] {
        model.usageSummary.dailyModelUsageDays.filter { usage in
            guard let date = UsageAggregator.date(fromDayString: usage.day, timeZone: calendar.timeZone) else {
                return false
            }
            return date >= start && date <= end
        }
    }

    private func filteredSourceUsage(start: Date, end: Date, calendar: Calendar) -> [DailySourceUsage] {
        model.usageSummary.dailySourceUsageDays.filter { usage in
            guard let date = UsageAggregator.date(fromDayString: usage.day, timeZone: calendar.timeZone) else {
                return false
            }
            return date >= start && date <= end
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Text("AgentBar")
                .font(.system(size: 16, weight: .semibold))
                .agentBarPrimaryText()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            headerActions
        }
    }

    @ViewBuilder
    private var headerActions: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 4) { headerButtons }
        } else {
            headerButtons
        }
        #else
        headerButtons
        #endif
    }

    private var headerButtons: some View {
        HStack(spacing: 7) {
            Button {
                withAnimation(reducesMotion ? nil : .easeOut(duration: 0.16)) {
                    showsUsageRangeControl.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .semibold))
                    Text(selectedUsageRange.title(copy: copy)).monospacedDigit()
                    Image(systemName: showsUsageRangeControl ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .buttonStyle(AgentBarGlassButtonStyle())
            .help(showsUsageRangeControl ? copy.collapseRange : copy.expandRange)

            Button {
                Task { await model.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(AgentBarGlassButtonStyle(isIcon: true))
            .accessibilityLabel(copy.refresh)
            .help(copy.refresh)
            .disabled(model.isRefreshing)
            .opacity(model.isRefreshing ? 0.55 : 1)

            Button {
                let menuBarWindow = NSApp.keyWindow
                let settingsWindow = SettingsWindowManager.shared.show(model: model)
                if menuBarWindow !== settingsWindow {
                    menuBarWindow?.orderOut(nil)
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(AgentBarGlassButtonStyle(isIcon: true))
            .accessibilityLabel(copy.settings)
            .help(copy.settings)
        }
    }

    private var footer: some View {
        HStack {
            Text(model.errorMessage == nil ? lastRefreshText : copy.statusMessage(model.statusMessage))
                .font(.caption)
                .foregroundStyle(model.errorMessage == nil ? AgentBarStyle.secondaryText(colorScheme) : AgentBarStyle.red)
                .help(model.errorMessage ?? lastRefreshText)
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.caption.weight(.medium))
                    .agentBarSecondaryText()
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.quit)
            .help(copy.quit)
        }
    }

    private var lastRefreshText: String {
        guard let lastRefresh = model.lastRefresh else {
            return copy.notRefreshed
        }
        return copy.updated(at: lastRefresh)
    }
}

struct GrokQuotaCardView: View {
    let state: GrokQuotaCardState
    let basis: CodexQuotaPercentBasis
    let refreshFailureMessage: String?
    let now: Date
    let language: AppLanguage
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsProductUsage = false

    var body: some View {
        switch state {
        case .loading:
            statusCard(message: text("Refreshing quota...", "正在刷新额度…"), systemImage: "arrow.triangle.2.circlepath")
        case let .ready(snapshot, isStale):
            readyCard(snapshot: snapshot, isStale: isStale)
        case .unsupportedAPIKey:
            statusCard(
                message: text("API key mode does not expose Grok subscription quota. Sign in with grok login.", "API key 模式不提供 Grok 订阅余量，请运行 grok login 登录。"),
                systemImage: "key.slash"
            )
        case .notConfigured:
            statusCard(message: text("Grok Build is not configured\ngrok login", "Grok Build 未配置\ngrok login"), systemImage: "terminal")
        case .notLoggedIn:
            statusCard(message: text("Not signed in. Run grok login", "未登录，请运行 grok login"), systemImage: "person.crop.circle.badge.exclamationmark")
        case let .error(message):
            statusCard(message: message, systemImage: "exclamationmark.triangle", severity: .critical)
        }
    }

    private func readyCard(snapshot: GrokQuotaSnapshot, isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        statusDot(snapshot.severity)
                        Text("Grok Build")
                            .font(.headline)
                    }
                    Text(refreshText(snapshot: snapshot, isStale: isStale))
                        .font(.caption)
                        .foregroundStyle(refreshFailureMessage == nil ? AgentBarStyle.secondaryText(colorScheme) : AgentBarStyle.red)
                }
                Spacer()
                Text(AgentBarFormatters.percent(displayPercent(snapshot)))
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color(for: snapshot.severity))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(localizedPeriod(snapshot.periodLabel))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(AgentBarFormatters.percent(displayPercent(snapshot))) \(basisLabel)")
                        .font(.caption.monospacedDigit())
                        .agentBarSecondaryText()
                }
                AgentBarProgressBar(value: displayPercent(snapshot) / 100, tint: color(for: snapshot.severity))
                HStack {
                    Text(text("Resets", "重置"))
                    Spacer()
                    Text(AgentBarFormatters.relativeReset(from: now, to: snapshot.resetsAt, language: language))
                        .monospacedDigit()
                }
                .font(.caption2)
                .agentBarSecondaryText()
            }

            if !snapshot.productUsage.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Label(text("Usage by source", "来源用量"), systemImage: "square.stack.3d.up")
                            .font(.caption.weight(.semibold))

                        Spacer()

                        Button {
                            showsProductUsage.toggle()
                        } label: {
                            Image(systemName: showsProductUsage ? "eye.slash" : "eye")
                                .imageScale(.small)
                        }
                        .buttonStyle(AgentBarIconButtonStyle())
                        .help(showsProductUsage
                            ? text("Hide source usage", "隐藏来源用量")
                            : text("Show source usage", "显示来源用量"))
                        .accessibilityLabel(showsProductUsage
                            ? text("Hide source usage", "隐藏来源用量")
                            : text("Show source usage", "显示来源用量"))
                    }

                    if showsProductUsage {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(snapshot.productUsage) { usage in
                                productUsageRow(usage)
                            }
                        }
                    }
                }
            }

            if let used = snapshot.usedCents, let limit = snapshot.includedCents {
                HStack {
                    Label(text("Included spend", "订阅消费"), systemImage: "creditcard")
                    Spacer()
                    Text("\(AgentBarFormatters.usd(Double(abs(used)) / 100)) / \(AgentBarFormatters.usd(Double(abs(limit)) / 100))")
                        .monospacedDigit()
                }
                .font(.caption)
                .agentBarSecondaryText()
            }

            if let refreshFailureMessage {
                Label(refreshFailureMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(AgentBarStyle.red)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .agentBarCard(padding: 12)
    }

    private func statusCard(
        message: String,
        systemImage: String,
        severity: CodexQuotaSeverity = .ok
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                statusDot(severity)
                Text("Grok Build")
                    .font(.headline)
                Spacer()
                Image(systemName: systemImage)
                    .foregroundStyle(color(for: severity))
            }
            Text(message)
                .font(.callout)
                .foregroundStyle(severity == .critical ? AgentBarStyle.red : AgentBarStyle.secondaryText(colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .agentBarCard(padding: 12)
    }

    private func refreshText(snapshot: GrokQuotaSnapshot, isStale: Bool) -> String {
        let time = snapshot.fetchedAt.formatted(date: .omitted, time: .shortened)
        if refreshFailureMessage != nil {
            return text("Refresh failed · cached \(time)", "刷新失败 · 缓存于 \(time)")
        }
        if isStale {
            return text("Cached \(time)", "缓存于 \(time)")
        }
        return text("Updated \(time)", "更新于 \(time)")
    }

    private func localizedPeriod(_ value: String) -> String {
        switch value {
        case "Weekly": return text("Weekly limit", "每周限额")
        case "Monthly": return text("Monthly limit", "每月限额")
        default: return text("Usage limit", "使用限额")
        }
    }

    private func displayPercent(_ snapshot: GrokQuotaSnapshot) -> Double {
        switch basis {
        case .used:
            return snapshot.usedPercent
        case .remaining:
            return snapshot.remainingPercent
        }
    }

    private var basisLabel: String {
        switch basis {
        case .used:
            return text("used", "已用")
        case .remaining:
            return text("remaining", "剩余")
        }
    }

    private func productUsageRow(_ usage: GrokQuotaProductUsage) -> some View {
        let tint = productColor(usage.product)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(productName(usage.product))
                    .font(.caption)
                    .lineLimit(1)
                Spacer()
                Text(AgentBarFormatters.percent(usage.usagePercent))
                    .font(.caption.monospacedDigit().weight(.semibold))
            }
            AgentBarProgressBar(value: usage.usagePercent / 100, tint: tint)
        }
    }

    private func productName(_ product: String) -> String {
        switch normalizedProduct(product) {
        case "0", "PRODUCT_THIRD_PARTY":
            return text("Third party", "第三方")
        case "1", "PRODUCT_API":
            return "API"
        case "2", "PRODUCT_GROK_BUILD":
            return "Grok Build"
        case "3", "PRODUCT_GROK_PLUGINS":
            return "Grok Plugins"
        case "4", "PRODUCT_CHAT":
            return text("Chat", "聊天")
        case "5", "PRODUCT_IMAGINE":
            return text("Imagine", "图像")
        case "6", "PRODUCT_VOICE":
            return text("Voice", "语音")
        default:
            return product
                .replacingOccurrences(of: "PRODUCT_", with: "", options: [.caseInsensitive])
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    private func productColor(_ product: String) -> Color {
        switch normalizedProduct(product) {
        case "1", "PRODUCT_API": return .indigo
        case "2", "PRODUCT_GROK_BUILD": return AgentBarStyle.accent(colorScheme)
        case "3", "PRODUCT_GROK_PLUGINS": return .orange
        case "4", "PRODUCT_CHAT": return .cyan
        case "5", "PRODUCT_IMAGINE": return .purple
        case "6", "PRODUCT_VOICE": return .pink
        default: return .gray
        }
    }

    private func normalizedProduct(_ product: String) -> String {
        product.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private func statusDot(_ severity: CodexQuotaSeverity) -> some View {
        Circle().fill(color(for: severity)).frame(width: 8, height: 8)
    }

    private func color(for severity: CodexQuotaSeverity) -> Color {
        switch severity {
        case .ok: return AgentBarStyle.accent(colorScheme)
        case .warning: return AgentBarStyle.yellow
        case .critical: return AgentBarStyle.red
        }
    }

    private func text(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}

struct CodexQuotaCardView: View {
    let state: CodexQuotaCardState
    let quotaItems: [CodexMenuBarQuotaItem]
    let refreshFailureMessage: String?
    let resetCreditsState: CodexResetCreditsState
    let resetCreditsRefreshFailure: String?
    let now: Date
    let language: AppLanguage
    let onQueryResetCredits: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var redactsAccountEmail = false
    @State private var hidesResetCredits = true
    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        switch state {
        case .loading:
            statusCard(
                title: "Codex",
                message: copy.refreshingQuota,
                severity: .ok,
                systemImage: "arrow.triangle.2.circlepath"
            )
        case let .ready(snapshot, isStale):
            readyCard(snapshot: snapshot, isStale: isStale)
        case .unsupportedAPIKey:
            statusCard(
                title: "Codex",
                message: copy.unsupportedAPIKey,
                severity: .ok,
                systemImage: "key.slash"
            )
        case .notConfigured:
            statusCard(
                title: "Codex",
                message: copy.codexNotConfigured,
                severity: .ok,
                systemImage: "terminal"
            )
        case .notLoggedIn:
            statusCard(
                title: "Codex",
                message: copy.codexNotLoggedIn,
                severity: .ok,
                systemImage: "person.crop.circle.badge.exclamationmark"
            )
        case let .error(message):
            statusCard(
                title: "Codex",
                message: message,
                severity: .critical,
                systemImage: "exclamationmark.triangle"
            )
        }
    }

    private func readyCard(snapshot: CodexQuotaSnapshot, isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        statusDot(snapshot.severity)
                        Text(snapshot.displayPlan)
                            .font(.headline)
                    }
                    Text(refreshStatusText(snapshot: snapshot, isStale: isStale))
                        .font(.caption)
                        .foregroundStyle(refreshFailureMessage == nil ? AgentBarStyle.secondaryText(colorScheme) : AgentBarStyle.red)
                }

                Spacer()

                Text(AgentBarFormatters.percent(headerPercent(in: snapshot)))
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color(for: visibleSeverity(in: snapshot)))
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(CodexMenuBarQuotaItem.supportedKeys.filter { snapshot.window(for: $0) != nil }) { key in
                    MeterRowView(
                        window: snapshot.window(for: key),
                        key: key,
                        basis: quotaItem(for: key).basis,
                        now: now,
                        language: language
                    )
                }
            }

            if let accountDisplayName = snapshot.accountDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !accountDisplayName.isEmpty {
                HStack(spacing: 8) {
                    Label(displayAccountName(accountDisplayName), systemImage: "person.crop.circle")
                        .lineLimit(1)
                    Spacer()
                    staleText(isStale: isStale, snapshot: snapshot)
                    Button {
                        redactsAccountEmail.toggle()
                    } label: {
                        Image(systemName: redactsAccountEmail ? "eye" : "eye.slash")
                            .imageScale(.small)
                    }
                    .buttonStyle(AgentBarIconButtonStyle())
                    .help(redactsAccountEmail ? copy.showEmail : copy.hideEmail)
                }
                .font(.caption)
                .foregroundStyle(isStale ? AgentBarStyle.secondaryText(colorScheme) : AgentBarStyle.primaryText(colorScheme))
            } else if isStale {
                HStack {
                    Spacer()
                    staleText(isStale: isStale, snapshot: snapshot)
                }
                .font(.caption)
                .agentBarSecondaryText()
            }

            if let refreshFailureMessage {
                Label(refreshFailureMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(AgentBarStyle.red)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            resetCreditsPanel
        }
        .agentBarCard(padding: 12)
    }

    @ViewBuilder
    private func staleText(isStale: Bool, snapshot: CodexQuotaSnapshot) -> some View {
        if isStale {
            Text(AgentBarFormatters.relativeAge(from: now, to: snapshot.fetchedAt))
                .agentBarSecondaryText()
        }
    }

    private func refreshStatusText(snapshot: CodexQuotaSnapshot, isStale: Bool) -> String {
        copy.refreshStatus(snapshot: snapshot, isStale: isStale, failed: refreshFailureMessage != nil)
    }

    private func statusCard(
        title: String,
        message: String,
        severity: CodexQuotaSeverity,
        systemImage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                statusDot(severity)
                Text(title)
                    .font(.headline)
                Spacer()
                Image(systemName: systemImage)
                    .foregroundStyle(color(for: severity))
            }

            Text(message)
                .font(.callout)
                .foregroundStyle(severity == .critical ? AgentBarStyle.red : AgentBarStyle.secondaryText(colorScheme))
                .fixedSize(horizontal: false, vertical: true)

            resetCreditsPanel
        }
        .agentBarCard(padding: 12)
    }

    private var resetCreditsPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()

            HStack(spacing: 8) {
                Label(copy.resetCredits, systemImage: "arrow.counterclockwise.circle")
                    .font(.caption.weight(.semibold))

                Spacer()

                Button {
                    hidesResetCredits.toggle()
                } label: {
                    Image(systemName: hidesResetCredits ? "eye" : "eye.slash")
                        .imageScale(.small)
                }
                .buttonStyle(AgentBarIconButtonStyle())
                .help(hidesResetCredits ? copy.showResetCredits : copy.hideResetCredits)

                Button {
                    onQueryResetCredits()
                } label: {
                    Image(systemName: resetCreditsState == .loading ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .imageScale(.small)
                }
                .buttonStyle(AgentBarIconButtonStyle())
                .disabled(resetCreditsState == .loading)
                .help(copy.queryResetCredits)
            }

            if hidesResetCredits {
                Label(copy.resetCreditsHidden, systemImage: "lock")
                    .font(.caption)
                    .agentBarSecondaryText()
            } else {
                resetCreditsContent
            }
        }
    }

    @ViewBuilder
    private var resetCreditsContent: some View {
        switch resetCreditsState {
        case .idle:
            EmptyView()
        case .loading:
            Label(copy.queryingResetCredits, systemImage: "clock")
                .font(.caption)
                .agentBarSecondaryText()
        case let .ready(snapshot):
            VStack(alignment: .leading, spacing: 8) {
                resetCreditsSummary(snapshot)

                if let resetCreditsRefreshFailure {
                    Label(resetCreditsRefreshFailure, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(AgentBarStyle.red)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if snapshot.allCredits.isEmpty {
                    Label(copy.noResetCredits, systemImage: "tray")
                        .font(.caption)
                        .agentBarSecondaryText()
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(copy.allResetCredits)
                            .font(.caption2.weight(.semibold))
                            .agentBarSecondaryText()

                        ForEach(snapshot.allCredits) { credit in
                            resetCreditRow(credit)
                        }
                    }
                }
            }
        case let .error(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(AgentBarStyle.red)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func resetCreditsSummary(_ snapshot: CodexResetCreditsSnapshot) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(snapshot.availableCount)")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text(copy.availableResetCredits)
                    .font(.caption2)
                    .agentBarSecondaryText()
            }
            .frame(width: 46, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.clock")
                        .imageScale(.small)
                    Text(copy.earliestExpiration)
                }
                .font(.caption2.weight(.semibold))
                .agentBarSecondaryText()

                Text(snapshot.earliestExpiration.map(resetCreditDateText) ?? copy.unavailable)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))
                .font(.caption2.monospacedDigit())
                .agentBarSecondaryText()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .circular)
                .fill(AgentBarStyle.fieldBackground(colorScheme))
        )
    }

    private func resetCreditRow(_ credit: CodexResetCredit) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Circle()
                .fill(resetCreditColor(credit.status))
                .frame(width: 6, height: 6)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(copy.resetCreditStatus(credit.status))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(resetCreditColor(credit.status))
                    Text(credit.resetType)
                        .font(.caption2)
                        .agentBarSecondaryText()
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    Text(copy.expires)
                    Text(credit.expiresAt.map(resetCreditDateText) ?? copy.unavailable)
                        .monospacedDigit()
                }
                .font(.caption2)
                .agentBarSecondaryText()
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .circular)
                .fill(AgentBarStyle.raisedBackground(colorScheme))
        )
    }

    private func resetCreditDateText(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .shortened)
    }

    private func resetCreditColor(_ status: String) -> Color {
        switch status.lowercased() {
        case "available":
            return AgentBarStyle.accent(colorScheme)
        case "redeemed":
            return AgentBarStyle.secondaryText(colorScheme)
        case "expired":
            return AgentBarStyle.red
        default:
            return AgentBarStyle.yellow
        }
    }

    private func statusDot(_ severity: CodexQuotaSeverity) -> some View {
        Circle()
            .fill(color(for: severity))
            .frame(width: 8, height: 8)
    }

    private func color(for severity: CodexQuotaSeverity) -> Color {
        switch severity {
        case .ok:
            return AgentBarStyle.accent(colorScheme)
        case .warning:
            return AgentBarStyle.yellow
        case .critical:
            return AgentBarStyle.red
        }
    }

    private var normalizedQuotaItems: [CodexMenuBarQuotaItem] {
        CodexMenuBarQuotaItem.normalized(quotaItems)
    }

    private var headerQuotaItems: [CodexMenuBarQuotaItem] {
        let enabled = normalizedQuotaItems.filter(\.isEnabled)
        return enabled.isEmpty ? normalizedQuotaItems : enabled
    }

    private func quotaItem(for key: CodexQuotaKey) -> CodexMenuBarQuotaItem {
        normalizedQuotaItems.first { $0.key == key } ?? CodexMenuBarQuotaItem(key: key)
    }

    private func headerPercent(in snapshot: CodexQuotaSnapshot) -> Double? {
        let availableItems = headerQuotaItems.filter { snapshot.window(for: $0.key) != nil }
        guard let firstItem = availableItems.first else { return nil }

        if availableItems.allSatisfy({ $0.basis == firstItem.basis }) {
            switch firstItem.basis {
            case .used:
                return availableItems
                    .compactMap { snapshot.window(for: $0.key)?.usedPercent }
                    .max()
            case .remaining:
                return availableItems
                    .compactMap { snapshot.window(for: $0.key)?.remainingPercent }
                    .min()
            }
        }

        guard let window = snapshot.window(for: firstItem.key) else { return nil }
        return percent(for: window, basis: firstItem.basis)
    }

    private func visibleHighestUsedPercent(in snapshot: CodexQuotaSnapshot) -> Double? {
        headerQuotaItems
            .compactMap { snapshot.window(for: $0.key)?.usedPercent }
            .max()
    }

    private func visibleSeverity(in snapshot: CodexQuotaSnapshot) -> CodexQuotaSeverity {
        visibleHighestUsedPercent(in: snapshot).map(CodexQuotaSeverity.severity(for:)) ?? .ok
    }

    private func displayAccountName(_ value: String) -> String {
        redactsAccountEmail ? redactedEmail(value) : value
    }

    private func redactedEmail(_ value: String) -> String {
        let parts = value.split(separator: "@", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return value }
        let local = parts[0]
        let first = local.first.map(String.init) ?? ""
        return "\(first)***@\(parts[1])"
    }
}

private func percent(for window: CodexQuotaWindow, basis: CodexQuotaPercentBasis) -> Double {
    switch basis {
    case .used:
        return window.usedPercent
    case .remaining:
        return window.remainingPercent
    }
}

struct MeterRowView: View {
    @Environment(\.colorScheme) private var colorScheme
    let window: CodexQuotaWindow?
    let key: CodexQuotaKey
    let basis: CodexQuotaPercentBasis
    let now: Date
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(key.label)
                    .font(.caption.weight(.semibold))
                    .frame(width: 24, alignment: .leading)
                Text(copy.quotaMeaning(key))
                    .font(.caption)
                    .agentBarSecondaryText()
                    .lineLimit(1)
                Spacer()
                Text(percentText)
                    .font(.caption.monospacedDigit().weight(.semibold))
            }

            AgentBarProgressBar(value: progressValue, tint: tint)

            HStack {
                Text(resetText)
                Spacer()
                Text(resetTimeText)
                    .monospacedDigit()
            }
            .font(.caption2)
            .agentBarSecondaryText()
        }
    }

    private var percentText: String {
        AgentBarFormatters.percent(window.map { percent(for: $0, basis: basis) })
    }

    private var progressValue: Double {
        guard let window else { return 0 }
        return max(0, min(1, percent(for: window, basis: basis) / 100))
    }

    private var tint: Color {
        guard let window else { return .secondary }
        switch window.severity {
        case .ok:
            return AgentBarStyle.accent(colorScheme)
        case .warning:
            return AgentBarStyle.yellow
        case .critical:
            return AgentBarStyle.red
        }
    }

    private var resetText: String {
        guard let window else { return copy.unavailable }
        if window.stale {
            return copy.stale
        }
        return AgentBarFormatters.relativeReset(from: now, to: window.resetsAt, language: language)
    }

    private var resetTimeText: String {
        guard let window, !window.stale else { return "" }
        if Calendar.current.isDate(window.resetsAt, inSameDayAs: now) {
            return window.resetsAt.formatted(date: .omitted, time: .shortened)
        }
        return window.resetsAt.formatted(date: .abbreviated, time: .shortened)
    }
}

enum UsagePanelRange: String, CaseIterable, Identifiable, Hashable {
    case today
    case sevenDays
    case thirtyDays
    case all
    case custom

    var id: String { rawValue }

    func title(copy: AgentBarCopy) -> String {
        switch self {
        case .today:
            return copy.today
        case .sevenDays:
            return copy.sevenDaysShort
        case .thirtyDays:
            return copy.thirtyDays
        case .all:
            return copy.all
        case .custom:
            return copy.custom
        }
    }

    func dateRange(today: Date, calendar: Calendar, customStart: Date, customEnd: Date) -> (start: Date, end: Date) {
        switch self {
        case .today:
            return (today, today)
        case .sevenDays:
            return (calendar.date(byAdding: .day, value: -6, to: today) ?? today, today)
        case .thirtyDays:
            return (calendar.date(byAdding: .day, value: -29, to: today) ?? today, today)
        case .all:
            return (.distantPast, today)
        case .custom:
            let start = calendar.startOfDay(for: customStart)
            let end = calendar.startOfDay(for: customEnd)
            return start <= end ? (start, end) : (end, start)
        }
    }
}

enum TopModelLimit: String, CaseIterable, Identifiable, Hashable {
    case three
    case five

    var id: String { rawValue }
    var count: Int { self == .three ? 3 : 5 }

    func title(copy: AgentBarCopy) -> String {
        self == .three ? copy.top3 : copy.top5
    }
}

enum UsageDetailsMode: String, CaseIterable, Identifiable, Hashable {
    case models
    case agents

    var id: String { rawValue }

    func title(copy: AgentBarCopy) -> String {
        switch self {
        case .models:
            return copy.model
        case .agents:
            return copy.agent
        }
    }
}

struct UsageWindowSnapshot {
    let range: UsagePanelRange
    let startDate: Date
    let endDate: Date
    let days: [DailyUsage]
    let modelDays: [DailyModelUsage]
    let sourceDays: [DailySourceUsage]

    var total: DailyUsage {
        days.reduce(DailyUsage(day: "range")) { $0.merging($1) }
    }

    var costUSD: Double? {
        let totalCost = days.compactMap(\.costUSD).reduce(0, +)
        return days.contains { $0.costUSD != nil } ? totalCost : nil
    }

    func topModels(limit: Int) -> [ModelUsageBreakdown] {
        var byModel: [String: ModelUsageBreakdown] = [:]
        for day in modelDays {
            byModel[day.model, default: ModelUsageBreakdown(model: day.model)].add(day)
        }
        return byModel.values
            .sorted { left, right in
                if left.totalTokens == right.totalTokens {
                    return left.model < right.model
                }
                return left.totalTokens > right.totalTokens
            }
            .prefix(limit)
            .map { $0 }
    }

    func topAgents(limit: Int) -> [AgentUsageBreakdown] {
        var bySource: [String: AgentUsageBreakdown] = [:]
        for day in sourceDays {
            bySource[day.source, default: AgentUsageBreakdown(source: day.source)].add(day)
        }
        return bySource.values
            .sorted { left, right in
                if left.totalTokens == right.totalTokens {
                    return left.source < right.source
                }
                return left.totalTokens > right.totalTokens
            }
            .prefix(limit)
            .map { $0 }
    }
}

struct ModelUsageBreakdown: Identifiable {
    var id: String { model }

    let model: String
    var inputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var cachedInputTokens: Int64 = 0
    var cacheCreationInputTokens: Int64 = 0
    var reasoningOutputTokens: Int64 = 0
    var costUSD: Double = 0

    var cachedTokens: Int64 {
        cachedInputTokens + cacheCreationInputTokens
    }

    var totalTokens: Int64 {
        inputTokens + outputTokens + cachedTokens + reasoningOutputTokens
    }

    mutating func add(_ usage: DailyModelUsage) {
        inputTokens += usage.inputTokens
        outputTokens += usage.outputTokens
        cachedInputTokens += usage.cachedInputTokens
        cacheCreationInputTokens += usage.cacheCreationInputTokens
        reasoningOutputTokens += usage.reasoningOutputTokens
        costUSD += usage.costUSD
    }
}

struct AgentUsageBreakdown: Identifiable {
    var id: String { source }

    let source: String
    var inputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var cachedInputTokens: Int64 = 0
    var cacheCreationInputTokens: Int64 = 0
    var reasoningOutputTokens: Int64 = 0
    var costUSD: Double = 0

    var cachedTokens: Int64 {
        cachedInputTokens + cacheCreationInputTokens
    }

    var totalTokens: Int64 {
        inputTokens + outputTokens + cachedTokens + reasoningOutputTokens
    }

    mutating func add(_ usage: DailySourceUsage) {
        inputTokens += usage.inputTokens
        outputTokens += usage.outputTokens
        cachedInputTokens += usage.cachedInputTokens
        cacheCreationInputTokens += usage.cacheCreationInputTokens
        reasoningOutputTokens += usage.reasoningOutputTokens
        costUSD += usage.costUSD
    }
}

private extension Calendar {
    static func agentBarCalendar(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

struct UsageRangeControlView: View {
    @Binding var selection: UsagePanelRange
    @Binding var customStartDate: Date
    @Binding var customEndDate: Date
    let language: AppLanguage
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingDateField: CustomDateField?

    private enum CustomDateField: Hashable {
        case start
        case end
    }

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(copy.range)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                    .frame(width: 42, alignment: .leading)
                AgentBarSegmentedPicker(
                    options: UsagePanelRange.allCases,
                    selection: $selection,
                    title: { $0.title(copy: copy) }
                )
                .frame(maxWidth: 380, alignment: .leading)
                Spacer(minLength: 0)
            }

            if selection == .custom {
                HStack(spacing: 8) {
                    compactDateField(copy.start, field: .start, date: $customStartDate)
                    compactDateField(copy.end, field: .end, date: $customEndDate)
                    Spacer(minLength: 0)
                }
            }
        }
        .agentBarCard()
    }

    private func compactDateField(_ title: String, field: CustomDateField, date: Binding<Date>) -> some View {
        Button {
            editingDateField = field
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .agentBarSecondaryText()
                Text(dateText(date.wrappedValue))
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .agentBarPrimaryText()
                Spacer(minLength: 0)
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .semibold))
                    .agentBarSecondaryText()
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .circular)
                    .fill(AgentBarStyle.fieldBackground(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .frame(width: 154, height: 28)
        .popover(isPresented: datePopoverBinding(for: field), arrowEdge: .bottom) {
            AgentBarCalendarPicker(
                title: title,
                date: date,
                language: language,
                onSelect: { editingDateField = nil }
            )
        }
    }

    private func datePopoverBinding(for field: CustomDateField) -> Binding<Bool> {
        Binding(
            get: { editingDateField == field },
            set: { isPresented in
                editingDateField = isPresented ? field : nil
            }
        )
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private struct AgentBarCalendarPicker: View {
    let title: String
    @Binding var date: Date
    let language: AppLanguage
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var visibleMonth: Date

    init(
        title: String,
        date: Binding<Date>,
        language: AppLanguage,
        onSelect: @escaping () -> Void
    ) {
        self.title = title
        self._date = date
        self.language = language
        self.onSelect = onSelect

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let month = calendar.dateInterval(of: .month, for: date.wrappedValue)?.start ?? date.wrappedValue
        self._visibleMonth = State(initialValue: month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                Spacer()
                Button {
                    moveMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(AgentBarIconButtonStyle())

                Button {
                    moveMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(AgentBarIconButtonStyle())
            }

            Text(monthTitle)
                .font(.callout.weight(.semibold))
                .agentBarPrimaryText()

            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(weekdayTitles, id: \.self) { title in
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .agentBarSecondaryText()
                        .frame(width: 26, height: 18)
                }

                ForEach(calendarCells.indices, id: \.self) { index in
                    if let day = calendarCells[index] {
                        Button {
                            date = day
                            onSelect()
                        } label: {
                            Text(dayNumber(day))
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .frame(width: 26, height: 24)
                                .foregroundStyle(isSelected(day) ? Color.white : AgentBarStyle.primaryText(colorScheme))
                                .background(dayBackground(day))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear
                            .frame(width: 26, height: 24)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 238)
        .agentBarPanelBackground()
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(26), spacing: 5), count: 7)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = language == .simplifiedChinese ? Locale(identifier: "zh_Hans") : Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = language == .simplifiedChinese ? "yyyy 年 M 月" : "MMM yyyy"
        return formatter.string(from: visibleMonth)
    }

    private var weekdayTitles: [String] {
        language == .simplifiedChinese
            ? ["日", "一", "二", "三", "四", "五", "六"]
            : ["S", "M", "T", "W", "T", "F", "S"]
    }

    private var calendarCells: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: visibleMonth) else {
            return []
        }

        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leadingEmptyDays = max(0, firstWeekday - 1)
        let dayCount = calendar.range(of: .day, in: .month, for: visibleMonth)?.count ?? 0
        var cells = Array<Date?>(repeating: nil, count: leadingEmptyDays)
        cells.append(contentsOf: (0..<dayCount).compactMap {
            calendar.date(byAdding: .day, value: $0, to: interval.start)
        })

        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return cells
    }

    private func moveMonth(by offset: Int) {
        visibleMonth = calendar.date(byAdding: .month, value: offset, to: visibleMonth) ?? visibleMonth
    }

    private func dayNumber(_ day: Date) -> String {
        String(calendar.component(.day, from: day))
    }

    private func isSelected(_ day: Date) -> Bool {
        calendar.isDate(day, inSameDayAs: date)
    }

    private func dayBackground(_ day: Date) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .circular)
            .fill(isSelected(day) ? AgentBarStyle.selectionFill(colorScheme) : AgentBarStyle.fieldBackground(colorScheme))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .stroke(isToday(day) && !isSelected(day) ? AgentBarStyle.accent(colorScheme).opacity(0.55) : Color.clear, lineWidth: 0.8)
            )
    }

    private func isToday(_ day: Date) -> Bool {
        calendar.isDateInToday(day)
    }
}

private struct PanelWindowOpeningObserver: NSViewRepresentable {
    let onOpen: () -> Void

    func makeNSView(context: Context) -> ObserverView {
        ObserverView()
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onOpen = onOpen
    }

    final class ObserverView: NSView {
        var onOpen: (() -> Void)?
        private var visibilityObservation: NSKeyValueObservation?
        private var cursorMonitor: Any?
        private var wasVisible = false

        deinit {
            removeCursorHandling()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            wasVisible = false
            installCursorHandling()
            refreshPanelChrome()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { removeCursorHandling() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func layout() {
            super.layout()
            window?.invalidateCursorRects(for: self)
            PanelCursorGuard.restoreArrowIfNeeded(in: window)
        }

        override func resetCursorRects() {
            discardCursorRects()
            let rect = bounds.isEmpty ? (superview?.bounds ?? bounds) : bounds
            guard !rect.isEmpty else { return }
            addCursorRect(rect, cursor: .arrow)
        }

        override func cursorUpdate(with event: NSEvent) {
            PanelCursorGuard.restoreArrowIfNeeded(in: window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        private func installCursorHandling() {
            guard let window else { return }
            PanelCursorGuard.engage(window)
            window.acceptsMouseMovedEvents = true
            visibilityObservation = window.observe(\.isVisible, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.updateVisibility() }
            }
            if cursorMonitor == nil {
                cursorMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .cursorUpdate, .mouseEntered]) { [weak self] event in
                    guard let self, let window = self.window, event.window === window || PanelCursorGuard.mouseIsOver(window) else {
                        return event
                    }
                    self.refreshPanelChrome()
                    DispatchQueue.main.async { [weak self] in
                        PanelCursorGuard.restoreArrowIfNeeded(in: self?.window)
                    }
                    return event
                }
            }
        }

        private func removeCursorHandling() {
            visibilityObservation = nil
            if let cursorMonitor {
                NSEvent.removeMonitor(cursorMonitor)
                self.cursorMonitor = nil
            }
            if PanelCursorGuard.window === window {
                PanelCursorGuard.window = nil
            }
        }

        private func updateVisibility() {
            refreshPanelChrome()
            let isVisible = window?.isVisible == true
            let didOpen = isVisible && !wasVisible
            wasVisible = isVisible
            if didOpen { onOpen?() }
        }

        private func refreshPanelChrome() {
            guard let window else { return }
            PanelCursorGuard.engage(window)
            guard window.styleMask.contains(.resizable) else {
                PanelCursorGuard.restoreArrowIfNeeded(in: window)
                return
            }
            window.styleMask.remove(.resizable)
            if let contentView = window.contentView {
                window.invalidateCursorRects(for: contentView)
                if let frameView = contentView.superview {
                    window.invalidateCursorRects(for: frameView)
                }
            }
            window.resetCursorRects()
            PanelCursorGuard.restoreArrowIfNeeded(in: window)
        }
    }
}

private enum PanelCursorGuard {
    static weak var window: NSWindow?
    private static var didInstall = false
    private static let resizeCursors = makeResizeCursors()
    private static let resizeImages = Set(resizeCursors.compactMap { cursor -> Data? in
        let data = cursor.image.tiffRepresentation
        return data?.isEmpty == false ? data : nil
    })
    private static let resizeGeometry = Set(resizeCursors.map { Geometry(size: $0.image.size, hotSpot: $0.hotSpot) })

    static func engage(_ window: NSWindow) {
        self.window = window
        installIfNeeded()
    }

    static func mouseIsOver(_ window: NSWindow) -> Bool {
        guard window.isVisible else { return false }
        return window.frame.insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation)
    }

    static func restoreArrowIfNeeded(in window: NSWindow?) {
        guard let window, mouseIsOver(window), isResizeCursor(NSCursor.current) else { return }
        NSCursor.arrow.set()
    }

    private static func installIfNeeded() {
        guard !didInstall else { return }
        didInstall = true
        guard let original = class_getInstanceMethod(NSCursor.self, #selector(NSCursor.set)),
              let replacement = class_getInstanceMethod(NSCursor.self, #selector(NSCursor.agentBar_set)) else { return }
        method_exchangeImplementations(original, replacement)
    }

    static func isResizeCursor(_ cursor: NSCursor) -> Bool {
        if resizeCursors.contains(where: { $0 === cursor }) { return true }
        if let data = cursor.image.tiffRepresentation, resizeImages.contains(data) { return true }
        let geometry = Geometry(size: cursor.image.size, hotSpot: cursor.hotSpot)
        return geometry.size != .zero && resizeGeometry.contains(geometry)
    }

    private static func makeResizeCursors() -> [NSCursor] {
        var cursors: [NSCursor] = [
            .resizeUp, .resizeDown, .resizeUpDown,
            .resizeLeft, .resizeRight, .resizeLeftRight
        ]
        if #available(macOS 15, *) {
            cursors.append(contentsOf: [
                .rowResize(directions: .up), .rowResize(directions: .down), .rowResize(directions: .all),
                .columnResize(directions: .left), .columnResize(directions: .right), .columnResize(directions: .all)
            ])
            let directions: [NSCursor.FrameResizeDirection.Set] = [.inward, .outward, .all]
            for position in NSCursor.FrameResizePosition.allCases {
                for direction in directions {
                    cursors.append(.frameResize(position: position, directions: direction))
                }
            }
        }
        return cursors
    }

    private struct Geometry: Hashable {
        let size: NSSize
        let hotSpot: NSPoint

        func hash(into hasher: inout Hasher) {
            hasher.combine(size.width)
            hasher.combine(size.height)
            hasher.combine(hotSpot.x)
            hasher.combine(hotSpot.y)
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.size == rhs.size && lhs.hotSpot == rhs.hotSpot
        }
    }
}

extension NSCursor {
    @objc dynamic func agentBar_set() {
        if let window = PanelCursorGuard.window, PanelCursorGuard.mouseIsOver(window), PanelCursorGuard.isResizeCursor(self) {
            NSCursor.arrow.agentBar_set()
            return
        }
        agentBar_set()
    }
}

struct UsageWindowSummaryView: View {
    @Environment(\.colorScheme) private var colorScheme
    let window: UsageWindowSnapshot
    let recentDays: ArraySlice<DailyUsage>
    let language: AppLanguage
    let openingAnimationID: Int

    private var copy: AgentBarCopy { AgentBarCopy(language: language) }

    var body: some View {
        let total = window.total
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(copy.usageOverviewTitle(window.range))
                        .font(.system(size: 11, weight: .medium))
                        .agentBarSecondaryText()
                    UsageTotalView(
                        tokens: total.totalTokens,
                        tokensLabel: copy.tokens,
                        openingAnimationID: window.range == .today ? openingAnimationID : nil
                    )
                    Text(AgentBarFormatters.usd(window.costUSD))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .agentBarSecondaryText()
                }
                Spacer(minLength: 0)
                recentChart
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { tokenBreakdown(total) }
                VStack(alignment: .leading, spacing: 4) { tokenBreakdown(total) }
            }
            .font(.caption.monospacedDigit())
            .agentBarSecondaryText()
        }
        .agentBarPrimaryText()
    }

    private var recentChart: some View {
        let maxTokens = max(1, recentDays.map(\.totalTokens).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(recentDays) { day in
                let intensity = Double(day.totalTokens) / Double(maxTokens)
                RoundedRectangle(cornerRadius: 2)
                    .fill(AgentBarStyle.accent(colorScheme).opacity(day.day == recentDays.last?.day ? 1 : 0.90))
                    .frame(minWidth: 5, maxWidth: 16)
                    .frame(height: max(3, intensity * 46))
            }
        }
        .frame(maxWidth: 148, minHeight: 46, alignment: .bottomTrailing)
        .padding(.bottom, 2)
        .accessibilityLabel(copy.recentUsage)
        .help(copy.recentUsage)
    }

    @ViewBuilder
    private func tokenBreakdown(_ total: DailyUsage) -> some View {
        Text("\(copy.input) \(AgentBarFormatters.compactTokens(total.inputTokens))")
        Text("\(copy.output) \(AgentBarFormatters.compactTokens(total.outputTokens + total.reasoningOutputTokens))")
        Text("\(copy.cached) \(AgentBarFormatters.compactTokens(total.cachedInputTokens + total.cacheCreationInputTokens))")
    }
}

struct ModelUsageDetailsView: View {
    let window: UsageWindowSnapshot
    @Binding var mode: UsageDetailsMode
    @Binding var topLimit: TopModelLimit
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(mode == .models ? copy.topModels : copy.agentUsage)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                Spacer()
                AgentBarSegmentedPicker(
                    options: UsageDetailsMode.allCases,
                    selection: $mode,
                    title: { $0.title(copy: copy) }
                )
                .frame(width: 126)
                AgentBarSegmentedPicker(
                    options: TopModelLimit.allCases,
                    selection: $topLimit,
                    title: { $0.title(copy: copy) }
                )
                .frame(width: 112)
            }

            if visibleRowsAreEmpty {
                Text(copy.noLocalUsageYet)
                    .font(.callout)
                    .agentBarSecondaryText()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                switch mode {
                case .models:
                    ForEach(models) { model in
                        ModelUsageDetailRow(model: model, maxTokens: modelMaxTokens, language: language)
                    }
                case .agents:
                    ForEach(agents) { agent in
                        AgentUsageDetailRow(agent: agent, maxTokens: agentMaxTokens, language: language)
                    }
                }
            }
        }
        .agentBarCard()
    }

    private var models: [ModelUsageBreakdown] {
        window.topModels(limit: topLimit.count)
    }

    private var agents: [AgentUsageBreakdown] {
        window.topAgents(limit: topLimit.count)
    }

    private var visibleRowsAreEmpty: Bool {
        switch mode {
        case .models:
            return models.isEmpty
        case .agents:
            return agents.isEmpty
        }
    }

    private var modelMaxTokens: Int64 {
        max(models.map(\.totalTokens).max() ?? 0, 1)
    }

    private var agentMaxTokens: Int64 {
        max(agents.map(\.totalTokens).max() ?? 0, 1)
    }
}

private struct ModelUsageDetailRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let model: ModelUsageBreakdown
    let maxTokens: Int64
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(model.model)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(AgentBarFormatters.compactTokens(model.totalTokens)) · \(AgentBarFormatters.usd(model.costUSD))")
                    .font(.caption.monospacedDigit())
                    .agentBarSecondaryText()
            }

            AgentBarProgressBar(value: Double(model.totalTokens) / Double(maxTokens), tint: AgentBarStyle.accent(colorScheme))

            HStack(spacing: 10) {
                tokenPart(copy.input, model.inputTokens)
                tokenPart(copy.output, model.outputTokens + model.reasoningOutputTokens)
                tokenPart(copy.cached, model.cachedTokens)
                Spacer(minLength: 0)
            }
        }
    }

    private func tokenPart(_ title: String, _ value: Int64) -> some View {
        Text("\(title) \(AgentBarFormatters.compactTokens(value))")
            .font(.caption2.monospacedDigit())
            .agentBarSecondaryText()
            .lineLimit(1)
    }
}

private struct AgentUsageDetailRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let agent: AgentUsageBreakdown
    let maxTokens: Int64
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(displayName(for: agent.source))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(AgentBarFormatters.compactTokens(agent.totalTokens)) · \(AgentBarFormatters.usd(agent.costUSD))")
                    .font(.caption.monospacedDigit())
                    .agentBarSecondaryText()
            }

            AgentBarProgressBar(value: Double(agent.totalTokens) / Double(maxTokens), tint: AgentBarStyle.accent(colorScheme))

            HStack(spacing: 10) {
                tokenPart(copy.input, agent.inputTokens)
                tokenPart(copy.output, agent.outputTokens + agent.reasoningOutputTokens)
                tokenPart(copy.cached, agent.cachedTokens)
                Spacer(minLength: 0)
            }
        }
    }

    private func tokenPart(_ title: String, _ value: Int64) -> some View {
        Text("\(title) \(AgentBarFormatters.compactTokens(value))")
            .font(.caption2.monospacedDigit())
            .agentBarSecondaryText()
            .lineLimit(1)
    }

    private func displayName(for source: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return copy.agent
        }
        switch trimmed.lowercased() {
        case "codex":
            return "Codex"
        case "claude-code":
            return "Claude Code"
        default:
            return titleCased(trimmed)
        }
    }

    private func titleCased(_ value: String) -> String {
        value
            .split { $0 == "-" || $0 == "_" || $0 == " " }
            .map { part in
                let lowercased = part.lowercased()
                return lowercased.prefix(1).uppercased() + lowercased.dropFirst()
            }
            .joined(separator: " ")
    }
}

private enum UsageBarChartGranularity {
    case day
    case month
}

struct UsageThirtyDayBarChartView: View {
    let days: [DailyUsage]
    let language: AppLanguage
    let onHoverChange: (Bool) -> Void

    var body: some View {
        UsageBarChartView(
            periods: days,
            title: AgentBarCopy(language: language).trend30Days,
            granularity: .day,
            language: language,
            onHoverChange: onHoverChange
        )
    }
}

struct UsageYearlyBarChartView: View {
    let months: [DailyUsage]
    let language: AppLanguage
    let onHoverChange: (Bool) -> Void

    var body: some View {
        UsageBarChartView(
            periods: months,
            title: AgentBarCopy(language: language).yearlyTrendTitle(year),
            granularity: .month,
            language: language,
            onHoverChange: onHoverChange
        )
    }

    private var year: Int {
        months.first.flatMap { Int($0.day.prefix(4)) } ?? Calendar.current.component(.year, from: Date())
    }
}

private struct UsageBarChartView: View {
    let periods: [DailyUsage]
    let title: String
    let granularity: UsageBarChartGranularity
    let language: AppLanguage
    let onHoverChange: (Bool) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredDay: DailyUsage?

    private let inputColor = Color(red: 0.32, green: 0.65, blue: 0.83)
    private let outputColor = Color(red: 0.66, green: 0.49, blue: 0.86)
    private var cachedColor: Color { AgentBarStyle.accent(colorScheme) }
    private let hoverCardWidth: CGFloat = 180
    private let hoverCardGap: CGFloat = 8
    private let barSpacing: CGFloat = 3

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8, style: .circular)
                .fill(AgentBarStyle.cardBackground(colorScheme))
            RoundedRectangle(cornerRadius: 8, style: .circular)
                .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .agentBarSecondaryText()
                    Spacer()
                    Text("\(AgentBarFormatters.compactTokens(totalTokens)) · \(AgentBarFormatters.usd(totalCost))")
                        .font(.caption.monospacedDigit())
                        .agentBarSecondaryText()
                }

                GeometryReader { proxy in
                    VStack(spacing: 3) {
                        HStack(alignment: .bottom, spacing: barSpacing) {
                            ForEach(periods) { period in
                                stackedBar(day: period, maxTokens: maxTokens, isHovered: hoveredDay?.day == period.day)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                    .onHover { isHovering in
                                        if isHovering {
                                            hoveredDay = period
                                        } else if hoveredDay?.day == period.day {
                                            hoveredDay = nil
                                        }
                                    }
                                    .accessibilityLabel(displayPeriod(period.day))
                                    .accessibilityValue(AgentBarFormatters.compactTokens(period.totalTokens))
                            }
                        }
                        .frame(width: proxy.size.width, height: 56, alignment: .bottom)
                        .overlay(alignment: .topLeading) {
                            if let hoveredDay {
                                UsagePeriodHoverCard(
                                    title: displayPeriod(hoveredDay.day),
                                    usage: hoveredDay,
                                    language: language,
                                    inputColor: inputColor,
                                    outputColor: outputColor,
                                    cachedColor: cachedColor
                                )
                                .zIndex(10)
                                .allowsHitTesting(false)
                                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading)))
                                .offset(x: hoverCardX(for: hoveredDay, chartWidth: proxy.size.width), y: 2)
                            }
                        }
                        .zIndex(hoveredDay == nil ? 0 : 10)

                        if granularity == .month {
                            monthAxisLabels
                        }
                    }
                    .animation(.easeOut(duration: 0.12), value: hoveredDay?.day)
                }
                .frame(height: granularity == .month ? 70 : 56)
            }
            .padding(8)
        }
        .onHover { isHovering in
            if !isHovering {
                hoveredDay = nil
            }
            onHoverChange(isHovering)
        }
    }

    private var totalTokens: Int64 {
        periods.reduce(Int64(0)) { $0 + $1.totalTokens }
    }

    private var totalCost: Double? {
        let values = periods.compactMap(\.costUSD)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    private var maxTokens: Int64 {
        max(periods.map(\.totalTokens).max() ?? 0, 1)
    }

    private func stackedBar(day: DailyUsage, maxTokens: Int64, isHovered: Bool) -> some View {
        let heightRatio = max(0.02, Double(day.totalTokens) / Double(maxTokens))
        return GeometryReader { proxy in
            let barHeight = max(2, proxy.size.height * heightRatio)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    segment(tokens: day.outputTokens + day.reasoningOutputTokens, total: day.totalTokens, barHeight: barHeight, color: outputColor)
                    segment(tokens: day.inputTokens, total: day.totalTokens, barHeight: barHeight, color: inputColor)
                    segment(tokens: day.cachedInputTokens + day.cacheCreationInputTokens, total: day.totalTokens, barHeight: barHeight, color: cachedColor)
                }
                .frame(height: barHeight)
                .frame(maxWidth: .infinity)
                .background(AgentBarStyle.track(colorScheme).opacity(day.totalTokens > 0 ? 0.18 : 0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .circular)
                        .stroke(isHovered ? AgentBarStyle.primaryText(colorScheme).opacity(0.78) : Color.clear, lineWidth: 1.2)
                )
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .circular))
                .scaleEffect(x: isHovered ? 1.08 : 1, y: 1, anchor: .bottom)
                .shadow(color: isHovered ? AgentBarStyle.primaryText(colorScheme).opacity(0.18) : .clear, radius: 5, y: 1)
            }
        }
    }

    private func segment(tokens: Int64, total: Int64, barHeight: CGFloat, color: Color) -> some View {
        let ratio = total > 0 ? Double(tokens) / Double(total) : 0
        return Rectangle()
            .fill(color)
            .frame(height: max(0, barHeight * ratio))
    }

    private func hoverCardX(for day: DailyUsage, chartWidth: CGFloat) -> CGFloat {
        guard chartWidth > hoverCardWidth else { return 0 }
        let periodCount = max(periods.count, 1)
        let index = periods.firstIndex { $0.day == day.day } ?? periodCount - 1
        let totalSpacing = barSpacing * CGFloat(max(periodCount - 1, 0))
        let columnWidth = max(0, chartWidth - totalSpacing) / CGFloat(periodCount)
        let barLeftX = CGFloat(index) * (columnWidth + barSpacing)
        let barRightX = barLeftX + columnWidth
        let leftSpace = barLeftX
        let rightSpace = chartWidth - barRightX
        let preferredX = rightSpace >= leftSpace
            ? barRightX + hoverCardGap
            : barLeftX - hoverCardWidth - hoverCardGap
        return min(max(2, preferredX), chartWidth - hoverCardWidth - 2)
    }

    private var monthAxisLabels: some View {
        HStack(spacing: 3) {
            ForEach(periods) { period in
                Text(shortMonth(period.day))
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .agentBarSecondaryText()
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 11)
    }

    private func displayPeriod(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3,
              let month = Int(parts[1]),
              let dayOfMonth = Int(parts[2]) else {
            return day
        }
        if granularity == .month {
            let year = Int(parts[0]) ?? Calendar.current.component(.year, from: Date())
            return language == .simplifiedChinese ? "\(year)年\(month)月" : "\(englishMonth(month)) \(year)"
        }
        if language == .simplifiedChinese {
            return "\(month)月\(dayOfMonth)日"
        }
        return "\(month)/\(dayOfMonth)"
    }

    private func shortMonth(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]) else { return day }
        return language == .simplifiedChinese ? "\(month)月" : englishMonth(month)
    }

    private func englishMonth(_ month: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard names.indices.contains(month - 1) else { return String(month) }
        return names[month - 1]
    }
}

struct UsagePeriodHoverCard: View {
    let title: String
    let usage: DailyUsage
    let language: AppLanguage
    let inputColor: Color
    let outputColor: Color
    let cachedColor: Color
    @Environment(\.colorScheme) private var colorScheme

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .agentBarPrimaryText()
                Spacer(minLength: 10)
                Text(AgentBarFormatters.usd(usage.costUSD))
                    .font(.caption2.monospacedDigit())
                    .agentBarSecondaryText()
            }

            miniStack
                .frame(height: 7)

            VStack(alignment: .leading, spacing: 4) {
                metricRow(title: copy.total, value: usage.totalTokens, color: AgentBarStyle.primaryText(colorScheme))
                metricRow(title: copy.input, value: usage.inputTokens, color: inputColor)
                metricRow(title: copy.output, value: usage.outputTokens + usage.reasoningOutputTokens, color: outputColor)
                metricRow(title: copy.cached, value: usage.cachedInputTokens + usage.cacheCreationInputTokens, color: cachedColor)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(width: 180)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .circular)
                .fill(AgentBarStyle.cardBackground(colorScheme))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 12, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .circular)
                .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
        )
    }

    private var miniStack: some View {
        GeometryReader { proxy in
            let total = max(usage.totalTokens, 1)
            let cachedWidth = proxy.size.width * CGFloat(Double(usage.cachedInputTokens + usage.cacheCreationInputTokens) / Double(total))
            let inputWidth = proxy.size.width * CGFloat(Double(usage.inputTokens) / Double(total))
            let outputWidth = proxy.size.width * CGFloat(Double(usage.outputTokens + usage.reasoningOutputTokens) / Double(total))
            HStack(spacing: 0) {
                cachedColor.frame(width: cachedWidth)
                inputColor.frame(width: inputWidth)
                outputColor.frame(width: outputWidth)
                AgentBarStyle.track(colorScheme)
                    .frame(width: max(0, proxy.size.width - cachedWidth - inputWidth - outputWidth))
            }
            .clipShape(Capsule())
        }
    }

    private func metricRow(title: String, value: Int64, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(title)
                .font(.caption2.weight(.semibold))
                .agentBarSecondaryText()
            Spacer(minLength: 8)
            Text(AgentBarFormatters.compactTokens(value))
                .font(.caption2.monospacedDigit().weight(.semibold))
                .agentBarPrimaryText()
                .frame(minWidth: 46, alignment: .trailing)
        }
    }

}

struct UsageTotalsView: View {
    let summary: UsageSummary
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        HStack(spacing: 8) {
            UsageTotalTile(
                title: copy.today,
                tokens: summary.today.totalTokens,
                cost: summary.today.costUSD,
                trend: trend(days: Array(summary.heatmapDays.suffix(7)))
            )
            UsageTotalTile(
                title: copy.sevenDaysShort,
                tokens: summary.sevenDayTokens,
                cost: summary.sevenDayCostUSD,
                trend: trend(days: Array(summary.heatmapDays.suffix(14)))
            )
            UsageTotalTile(
                title: copy.all,
                tokens: summary.allTimeTokens,
                cost: summary.allTimeCostUSD,
                trend: trend(days: sampledAllTimeDays)
            )
        }
    }

    private var sampledAllTimeDays: [HeatmapDay] {
        let days = summary.heatmapDays
        guard days.count > 18 else { return days }
        return (0..<18).map { index in
            let sourceIndex = Int((Double(index) / 17.0) * Double(days.count - 1))
            return days[sourceIndex]
        }
    }

    private func trend(days: [HeatmapDay]) -> UsageTileTrend {
        UsageTileTrend(
            tokens: days.map { Double($0.tokens) },
            costs: days.map(\.costUSD)
        )
    }
}

struct UsageTotalTile: View {
    let title: String
    let tokens: Int64
    let cost: Double?
    let trend: UsageTileTrend
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .leading) {
            UsageTileSparkline(trend: trend)
                .padding(.top, 26)
                .padding(.horizontal, 4)
                .opacity(colorScheme == .dark ? 0.44 : 0.34)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                Text(AgentBarFormatters.compactTokens(tokens))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text(AgentBarFormatters.usd(cost))
                    .font(.caption.monospacedDigit())
                    .agentBarSecondaryText()
            }
            .shadow(color: AgentBarStyle.cardBackground(colorScheme).opacity(0.76), radius: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 72, alignment: .leading)
        .agentBarCard()
    }
}

struct UsageTileTrend {
    let tokens: [Double]
    let costs: [Double]
}

private struct UsageTileSparkline: View {
    @Environment(\.colorScheme) private var colorScheme
    let trend: UsageTileTrend

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                sparkline(values: trend.costs, in: proxy.size, verticalOffset: 12)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.96, green: 0.48, blue: 0.68),
                                Color(red: 0.98, green: 0.64, blue: 0.22)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
                    )
                sparkline(values: trend.tokens, in: proxy.size, verticalOffset: 0)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.30, green: 0.66, blue: 0.88),
                                AgentBarStyle.accent(colorScheme)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                    )
            }
        }
        .allowsHitTesting(false)
    }

    private func sparkline(values: [Double], in size: CGSize, verticalOffset: CGFloat) -> Path {
        let normalized = normalizedValues(values)
        guard normalized.count > 1, size.width > 0, size.height > 0 else { return Path() }

        let chartHeight = max(8, size.height - 10)
        let step = size.width / CGFloat(normalized.count - 1)
        var path = Path()

        for index in normalized.indices {
            let x = CGFloat(index) * step
            let y = 6 + (1 - CGFloat(normalized[index])) * chartHeight * 0.72 + verticalOffset
            let point = CGPoint(x: x, y: min(size.height - 2, max(2, y)))
            if index == normalized.startIndex {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }

        return path
    }

    private func normalizedValues(_ values: [Double]) -> [Double] {
        guard values.count > 1 else { return [] }
        let maxValue = values.max() ?? 0
        let minValue = values.min() ?? 0
        guard maxValue > 0, maxValue > minValue else {
            return values.map { _ in maxValue > 0 ? 0.5 : 0 }
        }
        return values.map { ($0 - minValue) / (maxValue - minValue) }
    }
}

struct TopModelView: View {
    @Environment(\.colorScheme) private var colorScheme
    let modelUsage: ModelUsage?
    let language: AppLanguage

    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkline")
                .foregroundStyle(AgentBarStyle.accent(colorScheme))
            VStack(alignment: .leading, spacing: 3) {
                Text(copy.topModel)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                Text(modelUsage?.model ?? copy.noLocalUsageYet)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(AgentBarFormatters.compactTokens(modelUsage?.tokens ?? 0))
                    .font(.callout.monospacedDigit().weight(.semibold))
                Text(AgentBarFormatters.usd(modelUsage?.costUSD))
                    .font(.caption.monospacedDigit())
                    .agentBarSecondaryText()
            }
        }
        .agentBarCard()
    }
}

struct UsageHeatmapView: View {
    let days: [HeatmapDay]
    let language: AppLanguage
    let animationID: Int
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredDay: HeatmapDay?
    @State private var revealsGrid = false
    @State private var revealGeneration = 0

    private let cellSize: CGFloat = 10
    private let cellSpacing: CGFloat = 1
    private var copy: AgentBarCopy {
        AgentBarCopy(language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(copy.days365)
                    .font(.caption.weight(.semibold))
                    .agentBarSecondaryText()
                Spacer()
                legend
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: cellSpacing) {
                        ForEach(Array(weeks.enumerated()), id: \.offset) { weekIndex, week in
                            VStack(spacing: cellSpacing) {
                                ForEach(0..<7, id: \.self) { index in
                                    if index < week.count, let day = week[index] {
                                        HeatmapCellView(
                                            color: color(for: day.level),
                                            level: day.level,
                                            isRevealed: revealsGrid,
                                            delay: revealDelay(weekIndex: weekIndex, dayIndex: index),
                                            reduceMotion: reduceMotion
                                        )
                                        .frame(width: cellSize, height: cellSize)
                                            .help(tooltip(for: day))
                                            .onHover { isHovering in
                                                hoveredDay = isHovering ? day : nil
                                            }
                                    } else {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.clear)
                                            .frame(width: cellSize, height: cellSize)
                                    }
                                }
                            }
                            .id(weekIndex)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.leading, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear {
                    scrollToLatest(proxy)
                    playRevealAnimation()
                }
                .onChange(of: weeks.count) { _, _ in
                    scrollToLatest(proxy)
                    playRevealAnimation()
                }
                .onChange(of: animationID) { _, _ in
                    scrollToLatest(proxy)
                    playRevealAnimation()
                }
            }

            Text(hoveredDay.map(tooltip(for:)) ?? " ")
                .font(.caption2.monospacedDigit())
                .agentBarSecondaryText()
                .lineLimit(1)
        }
        .agentBarCard()
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text(copy.less)
            ForEach(0..<5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2)
                    .fill(color(for: level))
                    .frame(width: 10, height: 10)
            }
            Text(copy.more)
        }
        .font(.caption2)
        .agentBarSecondaryText()
    }

    private var weeks: [[HeatmapDay?]] {
        guard let first = days.first,
              let firstDate = UsageAggregator.date(fromDayString: first.day, timeZone: .current) else {
            return []
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let leadingEmptyDays = max(0, calendar.component(.weekday, from: firstDate) - 1)
        var cells = Array<HeatmapDay?>(repeating: nil, count: leadingEmptyDays)
        cells.append(contentsOf: days.map(Optional.some))

        var columns: [[HeatmapDay?]] = []
        var index = 0
        while index < cells.count {
            let end = min(index + 7, cells.count)
            var week = Array(cells[index..<end])
            if week.count < 7 {
                week.append(contentsOf: Array<HeatmapDay?>(repeating: nil, count: 7 - week.count))
            }
            columns.append(week)
            index += 7
        }
        return columns
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        let lastWeekIndex = weeks.count - 1
        guard lastWeekIndex >= 0 else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(lastWeekIndex, anchor: .trailing)
        }
    }

    private func playRevealAnimation() {
        guard !reduceMotion else {
            revealsGrid = true
            return
        }

        revealGeneration += 1
        let generation = revealGeneration
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            revealsGrid = false
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            guard generation == revealGeneration else { return }
            revealsGrid = true
        }
    }

    private func revealDelay(weekIndex: Int, dayIndex: Int) -> Double {
        let latestWeekIndex = max(weeks.count - 1, 0)
        let distanceFromLatest = max(0, latestWeekIndex - weekIndex)
        return min(0.72, Double(distanceFromLatest) * 0.012 + Double(dayIndex) * 0.018)
    }

    private func tooltip(for day: HeatmapDay) -> String {
        copy.tooltipTokens(
            day: day.day,
            tokens: day.tokens,
            cost: day.costUSD,
            model: displayModel(day.topModel)
        )
    }

    private func color(for level: Int) -> Color {
        let intensity: Double
        switch level {
        case 1: intensity = 0.29
        case 2: intensity = 0.49
        case 3: intensity = 0.73
        case 4: intensity = 1
        default: return AgentBarStyle.track(colorScheme).opacity(0.65)
        }
        return AgentBarStyle.accent(colorScheme).opacity(intensity)
    }

    private func displayModel(_ model: String?) -> String? {
        let trimmed = (model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "unknown" else {
            return nil
        }
        return trimmed
    }
}

private struct HeatmapCellView: View {
    let color: Color
    let level: Int
    let isRevealed: Bool
    let delay: Double
    let reduceMotion: Bool

    var body: some View {
        let visible = isRevealed || reduceMotion
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(Color.white.opacity(level > 0 ? 0.14 : 0), lineWidth: 0.5)
            )
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible ? 1 : 0.42)
            .brightness(visible || level == 0 ? 0 : 0.16)
            .animation(
                reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78).delay(delay),
                value: isRevealed
            )
    }
}
