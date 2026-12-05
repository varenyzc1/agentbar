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
            .padding(.bottom, 7)

            ForEach(providers) { provider in
                Divider()
                let reading = reading(for: provider, now: now)
                Button {
                    withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.16)) {
                        expandedProvider = expandedProvider == provider ? nil : provider
                    }
                } label: {
                    HStack(spacing: columnSpacing) {
                        HStack(spacing: 8) {
                            QuotaProviderLogo(provider: provider)
                            Text(provider.rawValue)
                                .font(.system(size: 12, weight: .medium))
                            if reading.isStale {
                                Image(systemName: "clock")
                                    .font(.system(size: 9))
                                    .help(copy.stale)
                                    .accessibilityHidden(true)
                            }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        if reading.isWeeklyOnly || (provider == .deepseek && reading.long != nil) {
                            quotaCell(reading.long, extraWidth: columnWidth + columnSpacing)
                        } else {
                            quotaCell(reading.short)
                            quotaCell(reading.long)
                        }
                    }
                    .frame(minHeight: 34)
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

    private struct Reading {
        var short: Value? = nil
        var long: Value? = nil
        var isStale = false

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
            return Reading(
                short: snapshot.mostConstrainedBucket(for: .fiveHour, now: now).map { Value(remaining: $0.remainingFraction * 100) },
                long: snapshot.mostConstrainedBucket(for: .weekly, now: now).map { Value(remaining: $0.remainingFraction * 100) },
                isStale: isStale
            )
        case .deepseek:
            guard case let .ready(snapshot, isStale) = model.deepseekBalanceState else { return Reading() }
            let amount = NSDecimalNumber(decimal: snapshot.total).doubleValue
            return Reading(long: Value(remaining: amount, period: snapshot.currency), isStale: isStale)
        }
    }
}
