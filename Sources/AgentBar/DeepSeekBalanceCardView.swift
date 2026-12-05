import AgentBarCore
import SwiftUI

enum DeepSeekBalanceCardState: Equatable {
    case loading
    case notConfigured
    case unavailable
    case ready(DeepSeekBalanceSnapshot, isStale: Bool)
}

struct DeepSeekBalanceCardView: View {
    let state: DeepSeekBalanceCardState
    let language: AppLanguage
    private var copy: AgentBarCopy { AgentBarCopy(language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(copy.panelModuleTitle(.deepseekQuota)).font(.headline)
            switch state {
            case .loading:
                label(text("Refreshing balance…", "正在刷新余额…"))
            case .notConfigured:
                label(text("Sign in to DeepSeek Harness to read the remaining balance.", "登录 DeepSeek Harness 后可读取剩余余额。"))
            case .unavailable:
                label(text("DeepSeek balance is unavailable.", "暂时无法读取 DeepSeek 余额。"))
            case let .ready(snapshot, isStale):
                row(text("Remaining", "剩余"), snapshot.total, snapshot.currency)
                row(text("Granted", "赠金"), snapshot.granted, snapshot.currency)
                row(text("Topped up", "充值"), snapshot.toppedUp, snapshot.currency)
                if isStale { label(copy.stale) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .agentBarCard(padding: 12)
    }

    private func row(_ title: String, _ amount: Decimal, _ currency: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(currency) \(String(format: "%.2f", NSDecimalNumber(decimal: amount).doubleValue))")
                .monospacedDigit()
        }
        .font(.caption)
    }

    private func label(_ value: String) -> some View {
        Text(value).font(.caption).agentBarSecondaryText()
    }

    private func text(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}
