import AgentBarCore
import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject {
    private let model: AgentBarModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var modelChanges: AnyCancellable?
    private var suppressStatusItemToggle = false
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
        if suppressStatusItemToggle {
            suppressStatusItemToggle = false
            return
        }
        if panel.isVisible {
            panel.orderOut(nil)
            item.button?.isHighlighted = false
        } else if let window = item.button?.window, let screen = window.screen {
            panel.statusItemRect = { [weak self] in
                self?.statusButtonScreenRect()
            }
            panel.onStatusItemClick = { [weak self] in
                guard let self else { return }
                suppressStatusItemToggle = true
                DispatchQueue.main.async { [weak self] in
                    self?.suppressStatusItemToggle = false
                }
            }
            panel.onClose = { [weak self] in
                self?.item.button?.isHighlighted = false
            }
            panel.show(below: window.frame, on: screen)
            item.button?.isHighlighted = true
            model.popoverOpened()
        }
    }

    private func statusButtonScreenRect() -> NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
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
    private var outsideCatchers: [OutsideClickPanel] = []
    private var appearanceObservers: [NSObjectProtocol] = []
    var statusItemRect: () -> NSRect? = { nil }
    var onStatusItemClick: () -> Void = {}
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
        level = .popUpMenu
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
        showOutsideCatchers()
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
        hideOutsideCatchers()
        super.orderOut(sender)
        onClose()
    }

    private func installDismissMonitors() {
        guard dismissMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .directTouch]
        let handle: (NSEvent) -> Void = { [weak self] event in
            self?.dismiss(for: event)
        }
        dismissMonitors = [
            NSEvent.addLocalMonitorForEvents(matching: mask) { event in
                handle(event)
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handle)
        ].compactMap { $0 }
    }

    fileprivate func dismiss(for event: NSEvent) {
        guard isVisible, Self.isDismissTrigger(event) else { return }
        let point = Self.screenPoint(of: event)
        let childFrames = childWindows?.filter(\.isVisible).map(\.frame) ?? []
        switch Self.dismissAction(at: point, panelFrame: frame, statusItemRect: statusItemRect(), childFrames: childFrames) {
        case .ignore:
            return
        case .statusItem:
            onStatusItemClick()
            orderOut(nil)
        case .outside:
            orderOut(nil)
        }
    }

    static func isDismissTrigger(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return true
        case .directTouch:
            if event.phase.contains(.began) { return true }
            let touches = event.touches(matching: .any, in: nil)
            if touches.contains(where: { $0.phase == .began }) { return true }
            return touches.isEmpty && event.phase.isEmpty
        default:
            return false
        }
    }

    static func screenPoint(of event: NSEvent) -> NSPoint {
        if let window = event.window {
            return window.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
        }
        if event.type == .directTouch {
            let touch = event.touches(matching: .began, in: nil).first
            if let touch {
                let point = touch.location(in: nil)
                if point != .zero { return point }
            }
        }
        if event.locationInWindow != .zero { return event.locationInWindow }
        return NSEvent.mouseLocation
    }

    static func dismissAction(
        at point: NSPoint,
        panelFrame: NSRect,
        statusItemRect: NSRect?,
        childFrames: [NSRect]
    ) -> PanelDismissAction {
        if let statusItemRect, statusItemRect.contains(point) { return .statusItem }
        if panelFrame.contains(point) { return .ignore }
        if childFrames.contains(where: { $0.contains(point) }) { return .ignore }
        return .outside
    }

    private func showOutsideCatchers() {
        var frames = NSScreen.screens.map(\.visibleFrame)
        if let statusFrame = statusItemRect() {
            frames.append(statusFrame.insetBy(dx: -6, dy: -6))
        }
        while outsideCatchers.count < frames.count {
            let catcher = OutsideClickPanel()
            catcher.onClick = { [weak self] in self?.orderOut(nil) }
            outsideCatchers.append(catcher)
        }
        for (frame, catcher) in zip(frames, outsideCatchers) {
            catcher.setFrame(frame, display: false)
            catcher.orderFront(nil)
        }
        for catcher in outsideCatchers.dropFirst(frames.count) {
            catcher.orderOut(nil)
        }
    }

    private func hideOutsideCatchers() {
        for catcher in outsideCatchers {
            catcher.orderOut(nil)
        }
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


enum PanelDismissAction: Equatable {
    case ignore
    case outside
    case statusItem
}

@MainActor
private final class OutsideClickPanel: NSPanel {
    var onClick: () -> Void = {}

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = NSColor.black.withAlphaComponent(0.001)
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = OutsideClickView(frame: .zero)
        view.autoresizingMask = [.width, .height]
        view.onClick = { [weak self] in self?.onClick() }
        contentView = view
    }

    required init?(coder: NSCoder) { nil }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class OutsideClickView: NSView {
    var onClick: () -> Void = {}

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        allowedTouchTypes = [.direct]
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func rightMouseDown(with event: NSEvent) { onClick() }
    override func otherMouseDown(with event: NSEvent) { onClick() }
    override func touchesBegan(with event: NSEvent) { onClick() }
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
