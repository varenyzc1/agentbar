import AppKit
import SwiftUI

struct CompactVerticalScroller: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func makeNSView(context: Context) -> ScrollerView {
        ScrollerView()
    }

    func updateNSView(_ view: ScrollerView, context: Context) {
        let opacity = contrast == .increased ? 1 : (colorScheme == .dark ? 0.64 : 0.70)
        view.tint = NSColor(AgentBarStyle.accent(colorScheme)).withAlphaComponent(opacity)
        view.applyStyle()
    }

    final class ScrollerView: NSView {
        var tint = NSColor.controlAccentColor
        private var isApplyingStyle = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyStyle()
        }

        override func layout() {
            super.layout()
            applyStyle()
        }

        func applyStyle() {
            guard !isApplyingStyle, let scrollView = enclosingScrollView else { return }
            isApplyingStyle = true
            defer { isApplyingStyle = false }

            // A legacy scroller insets the content once it appears. Keep this one overlaid so expanding the panel does not change its width.
            if scrollView.scrollerStyle != .overlay {
                scrollView.scrollerStyle = .overlay
            }
            scrollView.automaticallyAdjustsContentInsets = false
            let insets = scrollView.contentInsets
            if insets.top != 0 || insets.left != 0 || insets.bottom != 0 || insets.right != 0 {
                scrollView.contentInsets = NSEdgeInsetsZero
            }

            guard let original = scrollView.verticalScroller else { return }
            if let scroller = original as? ThemedScroller {
                scroller.tint = tint
                return
            }

            let scroller = ThemedScroller(frame: NSRect(x: 0, y: 0, width: 13, height: 100))
            scroller.controlSize = .small
            scroller.tint = tint
            scrollView.verticalScroller = scroller
            scrollView.tile()
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private final class ThemedScroller: NSScroller {
        override class var isCompatibleWithOverlayScrollers: Bool { true }

        var tint = NSColor.controlAccentColor {
            didSet {
                if tint != oldValue { needsDisplay = true }
            }
        }

        override func drawKnob() {
            guard isEnabled else { return }
            drawLine(in: rect(for: .knob), color: tint)
        }

        override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
            guard isEnabled, flag || scrollerStyle == .legacy else { return }
            drawLine(in: slotRect, color: tint.withAlphaComponent(tint.alphaComponent * (flag ? 0.34 : 0.18)))
        }

        private func drawLine(in rect: NSRect, color: NSColor) {
            let width: CGFloat = 3
            guard rect.width >= width, rect.height > 4 else { return }
            let line = NSRect(x: rect.midX - width / 2, y: rect.minY + 2, width: width, height: rect.height - 4)
            color.setFill()
            NSBezierPath(roundedRect: line, xRadius: width / 2, yRadius: width / 2).fill()
        }
    }
}
