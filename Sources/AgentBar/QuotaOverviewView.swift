import AgentBarCore
import SwiftUI

enum AgentBarQuotaProvider: String, CaseIterable, Identifiable {
    case codex = "Codex"
    case claude = "Claude"
    case antigravity = "Antigravity"
    case grok = "Grok"
    case deepseek = "DeepSeek"

    var id: Self { self }

    init?(module: PanelModule) {
        switch module {
        case .codexQuota: self = .codex
        case .claudeQuota: self = .claude
        case .grokQuota: self = .grok
        case .antigravityQuota: self = .antigravity
        case .deepseekQuota: self = .deepseek
        default: return nil
        }
    }
}

struct QuotaOverviewView<Detail: View>: View {
    @ObservedObject var model: AgentBarModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let providers: [AgentBarQuotaProvider]
    @Binding var expandedProvider: AgentBarQuotaProvider?
    let detail: (AgentBarQuotaProvider) -> Detail

    private var copy: AgentBarCopy { AgentBarCopy(language: model.settings.language) }
    private let columnWidth: CGFloat = 89
    private let columnSpacing: CGFloat = 12
    private let progressWidth: CGFloat = 38

    var body: some View {
        let now = Date()
        VStack(spacing: 0) {
            HStack(spacing: columnSpacing) {
                Text(copy.remainingQuota)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                columnHeader("5h")
                columnHeader("7d")
            }
            .padding(.vertical, 12)

            ForEach(providers) { provider in
                Divider()
                let reading = reading(for: provider, now: now)
                Button {
                    withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.16)) {
                        expandedProvider = expandedProvider == provider ? nil : provider
                    }
                } label: {
                    providerRow(provider, reading: reading)
                        .frame(minHeight: provider == .antigravity && reading.groups.count > 1 ? 0 : 32)
                        .frame(height: provider == .antigravity && reading.groups.count > 1 ? nil : 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(expandedProvider == provider ? copy.hideQuotaDetails : copy.showQuotaDetails)
                .accessibilityLabel(provider.rawValue)
                .accessibilityValue(accessibilityValue(for: reading, provider: provider))
                .accessibilityAddTraits(expandedProvider == provider ? .isSelected : [])

                if expandedProvider == provider {
                    detail(provider)
                        .padding(.vertical, 6)
                }
            }
        }
        .agentBarPrimaryText()
    }

    @ViewBuilder
    private func providerRow(_ provider: AgentBarQuotaProvider, reading: Reading) -> some View {
        if provider == .antigravity, reading.groups.count > 1 {
            HStack(alignment: .center, spacing: 8) {
                providerTitle(provider, isStale: reading.isStale)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(reading.groups) { group in
                        HStack(spacing: 4) {
                            Text(group.name)
                                .font(.system(size: 8, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .help(group.fullName)
                            quotaCell(group.short)
                            quotaCell(group.long)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: columnSpacing) {
                providerTitle(provider, isStale: reading.isStale)
                Spacer(minLength: 0)
                if reading.isWeeklyOnly || (provider == .deepseek && reading.long != nil) {
                    quotaCell(reading.long, extraWidth: columnWidth + columnSpacing)
                } else {
                    quotaCell(reading.short)
                    quotaCell(reading.long)
                }
            }
        }
    }

    private func providerTitle(_ provider: AgentBarQuotaProvider, isStale: Bool) -> some View {
        HStack(spacing: 8) {
            QuotaProviderLogo(provider: provider, side: 15)
            Text(provider.rawValue)
                .font(.system(size: 12, weight: .medium))
            if isStale {
                Image(systemName: "clock")
                    .font(.system(size: 9))
                    .help(copy.stale)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
    }

    private func columnHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .agentBarSecondaryText()
            .frame(width: columnWidth)
            .accessibilityHidden(true)
    }

    private func quotaCell(_ value: Value?, extraWidth: CGFloat = 0) -> some View {
        HStack(spacing: 6) {
            if let value {
                if value.period == nil {
                    AgentBarProgressBar(value: value.remaining / 100, tint: AgentBarStyle.accent(colorScheme))
                        .frame(width: progressWidth + extraWidth, height: 4)
                }
                Text(value.period.map { "\($0) \(String(format: "%.2f", value.remaining))" } ?? AgentBarFormatters.percent(value.remaining))
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .frame(minWidth: 32, alignment: .trailing)
            } else {
                Text("—")
                    .agentBarSecondaryText()
                    .frame(maxWidth: .infinity)
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .frame(width: columnWidth + extraWidth, alignment: .trailing)
        .accessibilityHidden(true)
    }

    private func accessibilityValue(for reading: Reading, provider: AgentBarQuotaProvider) -> String {
        if provider == .antigravity, reading.groups.count > 1 {
            let parts = reading.groups.map { group in
                "\(group.fullName) 5h \(described(group.short)), 7d \(described(group.long))"
            }
            return parts.joined(separator: "; ")
        }
        var parts: [String] = []
        if !reading.isWeeklyOnly, provider != .deepseek {
            parts.append("5h \(described(reading.short))")
        }
        let longLabel = reading.long?.period ?? "7d"
        parts.append("\(longLabel) \(described(reading.long))")
        if reading.isStale { parts.append(copy.stale) }
        return parts.joined(separator: ", ")
    }

    private func described(_ value: Value?) -> String {
        guard let value else { return copy.quotaUnavailable }
        guard let period = value.period, period.count == 3, period.allSatisfy(\.isUppercase) else {
            return AgentBarFormatters.percent(value.remaining)
        }
        return String(format: "%.2f", value.remaining)
    }

    private struct Value {
        let remaining: Double
        var period: String? = nil
    }

    private struct GroupReading: Identifiable {
        let id: String
        let name: String
        let fullName: String
        let short: Value?
        let long: Value?
    }

    private struct Reading {
        var short: Value? = nil
        var long: Value? = nil
        var isStale = false
        var groups: [GroupReading] = []

        var isWeeklyOnly: Bool {
            short == nil && long != nil && long?.period == nil
        }
    }

    private func reading(for provider: AgentBarQuotaProvider, now: Date) -> Reading {
        switch provider {
        case .codex:
            guard case let .ready(snapshot, isStale) = model.quotaState else { return Reading() }
            let current = snapshot.droppingExpiredWindows(now: now)
            return Reading(
                short: current?.window(for: .fiveHour).map { Value(remaining: $0.remainingPercent) },
                long: current?.window(for: .sevenDay).map { Value(remaining: $0.remainingPercent) },
                isStale: isStale
            )
        case .claude:
            guard case let .ready(snapshot, isStale) = model.claudeQuotaState else { return Reading() }
            let windows = snapshot.windows.filter { !$0.isExpired(at: now) }
            return Reading(
                short: windows.first { $0.key == .fiveHour }.map { Value(remaining: $0.remainingPercent) },
                long: windows.first { $0.key == .sevenDay }.map { Value(remaining: $0.remainingPercent) },
                isStale: isStale
            )
        case .grok:
            guard case let .ready(snapshot, isStale) = model.grokQuotaState else { return Reading() }
            let period: String?
            switch snapshot.periodLabel {
            case "Weekly": period = nil
            case "Monthly": period = copy.monthlyQuotaLabel
            default: period = copy.usage
            }
            return Reading(long: Value(remaining: snapshot.remainingPercent, period: period), isStale: isStale)
        case .antigravity:
            guard case let .ready(snapshot, isStale) = model.antigravityQuotaState else { return Reading() }
            let groups = snapshot.groups.map { group in
                GroupReading(
                    id: group.id,
                    name: antigravityGroupLabel(group.name),
                    fullName: group.name,
                    short: antigravityValue(group, window: .fiveHour),
                    long: antigravityValue(group, window: .weekly)
                )
            }
            return Reading(
                short: snapshot.mostConstrainedBucket(for: .fiveHour, now: now).map { Value(remaining: $0.remainingFraction * 100) },
                long: snapshot.mostConstrainedBucket(for: .weekly, now: now).map { Value(remaining: $0.remainingFraction * 100) },
                isStale: isStale,
                groups: groups
            )
        case .deepseek:
            guard case let .ready(snapshot, isStale) = model.deepseekBalanceState else { return Reading() }
            let amount = NSDecimalNumber(decimal: snapshot.total).doubleValue
            return Reading(long: Value(remaining: amount, period: snapshot.currency), isStale: isStale)
        }
    }

    private func antigravityValue(
        _ group: AntigravityQuotaSnapshot.Group, window: AntigravityQuotaWindow
    ) -> Value? {
        group.buckets.first { $0.cadence == window }?.remainingFraction.map { Value(remaining: $0 * 100) }
    }

    private func antigravityGroupLabel(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("gemini") { return "Gemini" }
        if lower.contains("claude") { return "Claude/GPT" }
        if name.count <= 14 { return name }
        return String(name.prefix(12)) + "…"
    }

}
