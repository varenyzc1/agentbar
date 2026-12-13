import AppKit
import SwiftUI

struct SettingsWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView {
        ChromeView(frame: .zero)
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.applyWindowAppearance()
    }

    final class ChromeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyWindowAppearance()
        }

        func applyWindowAppearance() {
            guard let window else { return }
            // Let the system draw one continuous window outline around its title and content.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
        }
    }
}
