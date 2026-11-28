import AgentBarCore
import SwiftUI

struct UsageTotalView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let tokens: Int64
    let tokensLabel: String
    let openingAnimationID: Int?

    var body: some View {
        let total = AgentBarFormatters.compactTokens(tokens)
        let accent = AgentBarStyle.accent(colorScheme)
        Group {
            if let openingAnimationID, !reducesMotion {
                Text(total)
                    .keyframeAnimator(initialValue: Entrance(), trigger: openingAnimationID) { label, frame in
                        label
                            .hidden()
                            .overlay(alignment: .leading) {
                                let count = frame.progress >= 1 ? tokens : Int64(Double(tokens) * frame.progress)
                                Text(AgentBarFormatters.compactTokens(count))
                                    .shadow(color: accent.opacity(frame.glow), radius: 9)
                                    .opacity(frame.opacity)
                                    .offset(y: frame.offset)
                                    .scaleEffect(frame.scale, anchor: .leading)
                            }
                    } keyframes: { _ in
                        KeyframeTrack(\.progress) {
                            MoveKeyframe(0)
                            LinearKeyframe(1, duration: 0.62, timingCurve: .easeOut)
                        }
                        KeyframeTrack(\.offset) {
                            MoveKeyframe(6)
                            LinearKeyframe(0, duration: 0.26, timingCurve: .easeOut)
                        }
                        KeyframeTrack(\.scale) {
                            MoveKeyframe(0.93)
                            CubicKeyframe(1.04, duration: 0.24)
                            CubicKeyframe(1, duration: 0.26, endVelocity: 0)
                        }
                        KeyframeTrack(\.opacity) {
                            MoveKeyframe(0.2)
                            LinearKeyframe(1, duration: 0.18, timingCurve: .easeOut)
                        }
                        KeyframeTrack(\.glow) {
                            MoveKeyframe(0.4)
                            LinearKeyframe(0.72, duration: 0.22)
                            LinearKeyframe(0, duration: 0.4, timingCurve: .easeOut)
                        }
                    }
            } else {
                Text(total)
            }
        }
        .font(.system(size: 32, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tokensLabel) \(total)")
    }

    private struct Entrance {
        var progress = 1.0
        var offset = 0.0
        var scale = 1.0
        var opacity = 1.0
        var glow = 0.0
    }
}
