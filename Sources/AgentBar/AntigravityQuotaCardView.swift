import AgentBarCore
import SwiftUI

struct AntigravityQuotaCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    let state: AntigravityQuotaCardState
    let language: AppLanguage

    private var copy: AgentBarCopy { AgentBarCopy(language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(copy.panelModuleTitle(.antigravityQuota))
                    .font(.headline)
                Spacer()
                if case let .ready(snapshot, _) = state {
                    Text(snapshot.source == .desktop ? text("Desktop", "桌面版") : "CLI")
                        .font(.caption)
                        .agentBarSecondaryText()
                }
            }

            switch state {
            case .loading:
                status(text("Refreshing quota…", "正在刷新额度…"))
            case .unavailable:
                status(text("Open Antigravity or sign in to agy to read quota.", "打开 Antigravity 或登录 agy 后可读额度。"))
            case let .ready(snapshot, isStale):
                ForEach(snapshot.groups) { group in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(group.name)
                            .font(.caption.weight(.semibold))
                        ForEach(group.buckets) { bucket in
                            quotaRow(bucket)
                        }
                    }
                }
                if isStale {
                    let locale = Locale(identifier: language == .english ? "en_US" : "zh_CN")
                    let date = snapshot.fetchedAt.formatted(
                        Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)
                    )
                    status(text("Cached · ", "缓存 · ") + date)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .agentBarCard(padding: 12)
    }

    private func quotaRow(_ bucket: AntigravityQuotaSnapshot.Bucket) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(windowLabel(bucket))
                Spacer(minLength: 6)
                Text(remainingLabel(bucket))
                    .monospacedDigit()
            }
            .font(.caption)
            if let fraction = bucket.remainingFraction {
                AgentBarProgressBar(value: fraction, tint: fraction == 0 ? .clear : quotaColor(fraction))
                    .accessibilityHidden(true)
            }
            let now = Date()
            if let resetsAt = bucket.resetsAt, resetsAt > now {
                status(AgentBarFormatters.relativeReset(from: now, to: resetsAt, language: language))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func windowLabel(_ bucket: AntigravityQuotaSnapshot.Bucket) -> String {
        switch bucket.cadence {
        case .fiveHour:
            return text("5 hours", "5 小时")
        case .weekly:
            return text("Weekly", "每周")
        case nil:
            return bucket.name
        }
    }

    private func remainingLabel(_ bucket: AntigravityQuotaSnapshot.Bucket) -> String {
        if let fraction = bucket.remainingFraction {
            let percent = AgentBarFormatters.percent(fraction * 100)
            return text("\(percent) remaining", "剩余 \(percent)")
        }
        if let amount = bucket.remainingAmount {
            return text("\(amount.formatted()) remaining", "剩余 \(amount.formatted())")
        }
        return text("Unavailable", "暂无数据")
    }

    private func quotaColor(_ remaining: Double) -> Color {
        if remaining <= 0.1 { return AgentBarStyle.red }
        if remaining <= 0.25 { return AgentBarStyle.yellow }
        return AgentBarStyle.accent(colorScheme)
    }

    private func text(_ english: String, _ simplifiedChinese: String) -> String {
        language == .simplifiedChinese ? simplifiedChinese : english
    }

    private func status(_ message: String) -> some View {
        Text(message)
            .font(.caption2)
            .agentBarSecondaryText()
    }
}
