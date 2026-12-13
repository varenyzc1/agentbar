import AgentBarCore
import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject {
    private let model: AgentBarModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var modelChanges: AnyCancellable?
    private lazy var panel = MenuBarPanel(model: model)

    init(model: AgentBarModel) {
        self.model = model
        super.init()
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: .leftMouseDown)
        updateLabel()
        modelChanges = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.updateLabel() }
    }

    private func updateLabel() {
        guard let button = item.button else { return }
        let pieces = model.menuBarPieces()
        let title = pieces.isEmpty ? model.menuBarTitle : MenuBarLayoutPresentation.title(pieces)
        if pieces.contains(where: \.showsLogo), let image = MenuBarStatusImage.render(pieces) {
            button.imagePosition = .imageOnly
            button.image = image
            button.title = ""
        } else {
            button.imagePosition = .imageLeading
            button.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil)
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.title = title
        }
        button.setAccessibilityLabel("AgentBar \(title)")
        button.toolTip = model.menuBarTooltip
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
            item.button?.isHighlighted = false
        } else if let window = item.button?.window, let screen = window.screen {
            panel.ignoresClick = { [weak self] point in
                self?.item.button?.window?.frame.contains(point) == true
            }
            panel.onClose = { [weak self] in
                self?.item.button?.isHighlighted = false
            }
            panel.show(below: window.frame, on: screen)
            item.button?.isHighlighted = true
            model.popoverOpened()
        }
    }
}

@MainActor
final class MenuBarPanel: NSPanel {
    private let hostingView: ClearHostingView<MenuBarPanelView>
    private let materialView: NSView
    private var anchor = NSRect.zero
    private var availableFrame = NSRect.zero
    private var panelSize = NSSize.zero
    private var dismissMonitors: [Any] = []
    private var appearanceObservers: [NSObjectProtocol] = []
    var ignoresClick: (NSPoint) -> Bool = { _ in false }
    var onClose: () -> Void = {}

    init(model: AgentBarModel) {
        hostingView = ClearHostingView(rootView: MenuBarPanelView(model: model))
        materialView = MenuBarPanel.makeMaterialView()
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hostingView.sizingOptions = []
        hostingView.rootView.onHeightChange = { [weak self] height in
            guard let self, height > 0 else { return }
            panelSize = NSSize(width: MenuBarPanelView.panelWidth, height: height)
            if isVisible {
                DispatchQueue.main.async { [weak self] in
                    guard let self, isVisible else { return }
                    applyResize()
                }
            }
        }
        installMaterial(materialView)
        contentView = materialView
        appearanceObservers = [
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil, queue: .main
            ) { [weak self] _ in Task { @MainActor in self?.applyMaterial() } },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil, queue: .main
            ) { [weak self] _ in Task { @MainActor in self?.applyMaterial() } }
        ]
        applyMaterial()
    }

    override var canBecomeKey: Bool { true }

    func show(below anchor: NSRect, on screen: NSScreen) {
        self.anchor = anchor
        availableFrame = screen.visibleFrame
        hostingView.rootView.openingAnimationID += 1
        applyMaterial()
        if panelSize == .zero {
            let initialSize = NSSize(width: MenuBarPanelView.panelWidth, height: availableFrame.height)
            setFrame(Self.frame(for: initialSize, below: anchor, in: availableFrame), display: false)
        }
        contentView?.layoutSubtreeIfNeeded()
        applyResize()
        makeKeyAndOrderFront(nil)
        installDismissMonitors()
    }

    private func applyResize() {
        guard panelSize.width > 0, panelSize.height > 0, !availableFrame.isEmpty else { return }
        let target = Self.frame(for: panelSize, below: anchor, in: availableFrame)
        guard !framesMatch(frame, target) else { return }
        setFrame(target, display: false)
        contentView?.layoutSubtreeIfNeeded()
        invalidateShadow()
    }

    private func framesMatch(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) < 0.5
            && abs(lhs.origin.y - rhs.origin.y) < 0.5
            && abs(lhs.width - rhs.width) < 0.5
            && abs(lhs.height - rhs.height) < 0.5
    }

    static func frame(for size: NSSize, below anchor: NSRect, in screen: NSRect) -> NSRect {
        let bounds = screen.insetBy(dx: 6, dy: 6)
        let top = min(anchor.minY - 6, bounds.maxY)
        let left = max(bounds.minX, min(round(anchor.midX - size.width / 2), bounds.maxX - size.width))
        let maxPanelHeight = max(420, screen.height - 80)
        let height = min(ceil(size.height), maxPanelHeight, max(0, top - bounds.minY))
        return NSRect(x: left, y: top - height, width: size.width, height: height)
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(sender)
    }

    override func orderOut(_ sender: Any?) {
        removeDismissMonitors()
        super.orderOut(sender)
        onClose()
    }

    private func installDismissMonitors() {
        guard dismissMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let handle: (NSEvent) -> Void = { [weak self] _ in
            guard let self, self.isVisible else { return }
            let point = NSEvent.mouseLocation
            if self.frame.contains(point) || self.ignoresClick(point) { return }
            if self.childWindows?.contains(where: { $0.isVisible && $0.frame.contains(point) }) == true { return }
            self.orderOut(nil)
        }
        dismissMonitors = [
            NSEvent.addLocalMonitorForEvents(matching: mask) { event in
                handle(event)
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handle)
        ].compactMap { $0 }
    }

    private func removeDismissMonitors() {
        for monitor in dismissMonitors {
            NSEvent.removeMonitor(monitor)
        }
        dismissMonitors.removeAll()
    }

    private static func makeMaterialView() -> MenuBarMaterialView {
        MenuBarMaterialView()
    }

    private func installMaterial(_ material: NSView) {
        (material as? MenuBarMaterialView)?.embed(hostingView)
    }

    private func applyMaterial() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if reduceTransparency {
            isOpaque = true
            backgroundColor = .windowBackgroundColor
            materialView.isHidden = true
            if contentView !== hostingView {
                contentView = hostingView
            }
            return
        }
        isOpaque = false
        backgroundColor = .clear
        materialView.isHidden = false
        if contentView !== materialView {
            installMaterial(materialView)
            contentView = materialView
        }
        (materialView as? MenuBarMaterialView)?.apply(dark: dark)
    }
}

private final class MenuBarMaterialView: NSView {
    private let blur = NSVisualEffectView()
    private let glass: NSView? = MenuBarMaterialView.makeGlass()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = MenuBarMaterialView.roundedMask(radius: 16)
        addSubview(blur)
        if let glass {
            addSubview(glass)
        }
    }

    required init?(coder: NSCoder) { nil }

    func embed(_ content: NSView) {
        #if compiler(>=6.2)
        if #available(macOS 26, *), let glass = glass as? NSGlassEffectView {
            glass.contentView = content
            return
        }
        #endif
        guard content.superview !== blur else { return }
        blur.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.bottomAnchor)
        ])
    }

    func apply(dark: Bool) {
        blur.material = .popover
        #if compiler(>=6.2)
        guard #available(macOS 26, *), let glass = glass as? NSGlassEffectView else { return }
        glass.style = .clear
        glass.tintColor = dark
            ? NSColor.black.withAlphaComponent(0.16)
            : NSColor.white.withAlphaComponent(0.05)
        #endif
    }

    override func layout() {
        super.layout()
        blur.frame = bounds
        glass?.frame = bounds
    }

    private static func makeGlass() -> NSView? {
        #if compiler(>=6.2)
        guard #available(macOS 26, *) else { return nil }
        let glass = NSGlassEffectView()
        glass.cornerRadius = 16
        return glass
        #else
        return nil
        #endif
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let size = NSSize(width: radius * 2 + 2, height: radius * 2 + 2)
        let image = NSImage(size: size, flipped: false) { bounds in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

private final class ClearHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}
