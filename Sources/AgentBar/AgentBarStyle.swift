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

    static func panelBackground(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.082, green: 0.125, blue: 0.213)
            : Color(red: 0.847, green: 0.898, blue: 0.980)
    }

    static func cardBackground(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.096, green: 0.133, blue: 0.201)
            : Color(red: 0.973, green: 0.983, blue: 1.00)
    }

    static func raisedBackground(_ colorScheme: ColorScheme, pressed: Bool = false) -> Color {
        if colorScheme == .dark {
            return pressed ? Color(red: 0.16, green: 0.24, blue: 0.37) : Color(red: 0.115, green: 0.169, blue: 0.258)
        }
        return pressed ? Color(red: 0.86, green: 0.92, blue: 1.0) : Color(red: 0.96, green: 0.976, blue: 1.00)
    }

    static func fieldBackground(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.077, green: 0.112, blue: 0.18)
            : Color(red: 0.926, green: 0.952, blue: 0.993)
    }

    static func stroke(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.25, green: 0.32, blue: 0.43)
            : Color(red: 0.78, green: 0.83, blue: 0.91)
    }

    static func selectedBackground(_ colorScheme: ColorScheme) -> Color {
        accent(colorScheme).opacity(colorScheme == .dark ? 0.23 : 0.13)
    }

    static func track(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.218, green: 0.274, blue: 0.365)
            : Color(red: 0.776, green: 0.827, blue: 0.916)
    }

    static func primaryText(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.944, green: 0.965, blue: 1.00)
            : Color(red: 0.066, green: 0.101, blue: 0.185)
    }

    static func secondaryText(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.70, green: 0.76, blue: 0.85)
            : Color(red: 0.31, green: 0.37, blue: 0.48)
    }
}

struct AgentBarPanelBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(AgentBarStyle.panelBackground(colorScheme))
    }
}

struct AgentBarWindowSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let isDark = colorScheme == .dark
        content.background {
            AgentBarSurfaceBackground()
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.72 : 0.98),
                                AgentBarStyle.accent(colorScheme).opacity(isDark ? 0.36 : 0.15),
                                Color.white.opacity(isDark ? 0.48 : 0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
                }
                .allowsHitTesting(false)
        }
    }
}

struct AgentBarSurfaceBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let accent = AgentBarStyle.accent(colorScheme)

        ZStack {
            AgentBarStyle.panelBackground(colorScheme)

            LinearGradient(
                stops: [
                    .init(color: accent.opacity(isDark ? 0.22 : 0.16), location: 0),
                    .init(color: .clear, location: 0.30),
                    .init(color: .white.opacity(isDark ? 0.045 : 0.56), location: 0.48),
                    .init(color: .clear, location: 0.72),
                    .init(color: .white.opacity(isDark ? 0.11 : 0.36), location: 0.80),
                    .init(color: .clear, location: 0.89),
                    .init(color: accent.opacity(isDark ? 0.26 : 0.19), location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            LinearGradient(
                stops: [
                    .init(color: .white.opacity(isDark ? 0.27 : 0.68), location: 0),
                    .init(color: .clear, location: 0.13),
                    .init(color: .clear, location: 0.91),
                    .init(color: .white.opacity(isDark ? 0.09 : 0.55), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

struct AgentBarCardStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .circular)
                    .fill(AgentBarStyle.cardBackground(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .circular)
                    .stroke(AgentBarStyle.stroke(colorScheme), lineWidth: 0.8)
            )
    }
}

extension View {
    func agentBarPanelBackground() -> some View {
        modifier(AgentBarPanelBackground())
    }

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
    var usesGlass = false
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
        .modifier(AgentBarSegmentedSurface(usesGlass: usesGlass))
        .accessibilityElement(children: .contain)
    }

    private func segmentBackground(for option: Option) -> some View {
        Capsule().fill(selection == option ? AgentBarStyle.selectionFill(colorScheme) : Color.clear)
    }
}

private struct AgentBarSegmentedSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let usesGlass: Bool

    func body(content: Content) -> some View {
        if usesGlass {
            content.agentBarGlass(in: Capsule())
        } else {
            content
                .background(AgentBarStyle.fieldBackground(colorScheme), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(AgentBarStyle.stroke(colorScheme), lineWidth: 0.6)
                        .allowsHitTesting(false)
                }
        }
    }
}

extension View {
    @ViewBuilder
    func agentBarGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            modifier(AgentBarGlassEffect(shape: shape, interactive: interactive))
        } else {
            modifier(AgentBarGlassFallback(shape: shape))
        }
        #else
        modifier(AgentBarGlassFallback(shape: shape))
        #endif
    }
}

private struct AgentBarGlassFallback<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        content
            .background(AgentBarStyle.raisedBackground(colorScheme), in: shape)
            .overlay {
                shape.strokeBorder(AgentBarStyle.stroke(colorScheme), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
    }
}

#if compiler(>=6.2)
@available(macOS 26, *)
private struct AgentBarGlassEffect<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorScheme) private var colorScheme
    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        if reducesTransparency {
            content.modifier(AgentBarGlassFallback(shape: shape))
        } else {
            content
                .glassEffect(
                    .regular.tint(AgentBarStyle.raisedBackground(colorScheme).opacity(0.54)).interactive(interactive),
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(colorScheme == .dark ? 0.38 : 0.98),
                                AgentBarStyle.accent(colorScheme).opacity(colorScheme == .dark ? 0.26 : 0.30)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
                }
        }
    }
}
#endif

struct AgentBarGlassButtonStyle: ButtonStyle {
    var isIcon = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .agentBarPrimaryText()
            .padding(.horizontal, isIcon ? 0 : 10)
            .frame(minWidth: 30, minHeight: 30)
            .contentShape(Capsule())
            .agentBarGlass(in: Capsule(), interactive: true)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
