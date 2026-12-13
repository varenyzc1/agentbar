import AppKit
import SwiftUI

enum AgentBarStyle {
    static let yellow = Color(red: 0.78, green: 0.55, blue: 0.08)
    static let red = Color(red: 0.78, green: 0.14, blue: 0.12)
    static func accent(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.36, green: 0.62, blue: 0.98)
            : Color(red: 0.145, green: 0.443, blue: 0.953)
    }

    static func selectionFill(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.16, green: 0.37, blue: 0.72)
            : Color(red: 0.035, green: 0.36, blue: 0.84)
    }

    static func cardBackground(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? .white.opacity(0.075) : .white.opacity(0.44)
    }

    static func raisedBackground(_ colorScheme: ColorScheme, pressed: Bool = false) -> Color {
        if pressed { return selectedBackground(colorScheme) }
        return .white.opacity(colorScheme == .dark ? 0.12 : 0.62)
    }

    static func fieldBackground(_ colorScheme: ColorScheme) -> Color {
        .black.opacity(colorScheme == .dark ? 0.16 : 0.045)
    }

    static func stroke(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? .white.opacity(0.16) : .black.opacity(0.13)
    }

    static func selectedBackground(_ colorScheme: ColorScheme) -> Color {
        accent(colorScheme).opacity(colorScheme == .dark ? 0.23 : 0.13)
    }

    static func track(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? .white.opacity(0.18) : .black.opacity(0.13)
    }

    static func primaryText(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.944, green: 0.965, blue: 1.00)
            : Color(red: 0.066, green: 0.101, blue: 0.185)
    }

    static func secondaryText(_ colorScheme: ColorScheme) -> Color {
        primaryText(colorScheme).opacity(0.82)
    }
}

struct AgentBarSurfaceBackground: View {
    enum Surface {
        case menuBar, settings
    }

    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let surface: Surface

    var body: some View {
        if surface == .menuBar {
            Color.clear
        } else {
            settingsSurface
        }
    }

    @ViewBuilder
    private var settingsSurface: some View {
        let shape = Rectangle()
        if reducesTransparency || contrast == .increased {
            shape.fill(Color(nsColor: .windowBackgroundColor))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                shape.fill(colorScheme == .dark ? .black.opacity(0.32) : .white.opacity(0.36))
                    .glassEffect(.regular, in: shape)
            } else {
                AgentBarWindowBlur()
            }
            #else
            AgentBarWindowBlur()
            #endif
        }
    }
}

private struct AgentBarWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct AgentBarCardStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let padding: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(padding)
            .background(AgentBarStyle.cardBackground(colorScheme), in: shape)
            .overlay(shape.strokeBorder(AgentBarStyle.stroke(colorScheme), lineWidth: 0.6))
    }
}

extension View {
    func agentBarCard(padding: CGFloat = 10) -> some View {
        modifier(AgentBarCardStyle(padding: padding))
    }

    func agentBarPrimaryText() -> some View {
        modifier(AgentBarTextColorStyle(kind: .primary))
    }

    func agentBarSecondaryText() -> some View {
        modifier(AgentBarTextColorStyle(kind: .secondary))
    }
}

struct AgentBarTextColorStyle: ViewModifier {
    enum Kind {
        case primary
        case secondary
    }

    @Environment(\.colorScheme) private var colorScheme
    let kind: Kind

    func body(content: Content) -> some View {
        switch kind {
        case .primary:
            content.foregroundStyle(AgentBarStyle.primaryText(colorScheme))
        case .secondary:
            content.foregroundStyle(AgentBarStyle.secondaryText(colorScheme))
        }
    }
}

struct AgentBarIconButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .agentBarPrimaryText()
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .fill(AgentBarStyle.raisedBackground(colorScheme, pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .circular))
    }
}

struct AgentBarCommandButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .agentBarPrimaryText()
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .fill(AgentBarStyle.raisedBackground(colorScheme, pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
            )
    }
}

struct AgentBarTextFieldStyle: TextFieldStyle {
    @Environment(\.colorScheme) private var colorScheme

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.caption.monospacedDigit())
            .textFieldStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .fill(AgentBarStyle.fieldBackground(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
            )
    }
}

struct AgentBarProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let clamped = max(0, min(1, value))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AgentBarStyle.track(colorScheme))
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: 6)
    }
}

struct AgentBarCheckbox: View {
    @Environment(\.colorScheme) private var colorScheme
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.square.fill" : "square")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isOn ? AgentBarStyle.accent(colorScheme) : AgentBarStyle.secondaryText(colorScheme))
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
    }
}

struct AgentBarSwitch: View {
    @Environment(\.colorScheme) private var colorScheme
    let isOn: Bool

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? AgentBarStyle.accent(colorScheme) : AgentBarStyle.track(colorScheme))
            Circle()
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.16), radius: 1, x: 0, y: 1)
                .padding(2)
        }
        .frame(width: 36, height: 20)
        .overlay(
            Capsule()
                .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
        )
        .contentShape(Capsule())
    }
}

struct AgentBarSegmentedPicker<Option: Identifiable & Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    let options: [Option]
    @Binding var selection: Option
    var isRaised = false
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(selection == option ? Color.white : AgentBarStyle.secondaryText(colorScheme))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .padding(.horizontal, 6)
                        .background(segmentBackground(for: option))
                        .contentShape(Capsule())
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            isRaised ? AgentBarStyle.raisedBackground(colorScheme) : AgentBarStyle.fieldBackground(colorScheme),
            in: Capsule()
        )
        .overlay {
            Capsule().strokeBorder(AgentBarStyle.stroke(colorScheme), lineWidth: 0.6)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    private func segmentBackground(for option: Option) -> some View {
        Capsule().fill(selection == option ? AgentBarStyle.selectionFill(colorScheme) : Color.clear)
    }
}

struct AgentBarHeaderButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    var isIcon = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .agentBarPrimaryText()
            .padding(.horizontal, isIcon ? 0 : 10)
            .frame(minWidth: 30, minHeight: 30)
            .contentShape(Capsule())
            .background(AgentBarStyle.raisedBackground(colorScheme, pressed: configuration.isPressed), in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    isHovered ? AgentBarStyle.accent(colorScheme) : AgentBarStyle.stroke(colorScheme),
                    lineWidth: isHovered ? 1 : 0.6
                )
                .allowsHitTesting(false)
            }
            .onHover { isHovered = $0 }
    }
}
