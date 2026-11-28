import AppKit
import SwiftUI

struct SettingsWindowChrome: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> ChromeView {
        let view = ChromeView(frame: .zero)
        view.color = color
        return view
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.color = color
        view.applyWindowAppearance()
    }

    final class ChromeView: NSView {
        var color = NSColor.windowBackgroundColor

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyWindowAppearance()
        }

        func applyWindowAppearance() {
            guard let window else { return }
            // Let the system draw one continuous window outline around its title and content.
            window.backgroundColor = color
            window.isOpaque = true
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
        }
    }
}
