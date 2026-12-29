import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings = AppSettings()
    private lazy var monitor = ServiceMonitor(settings: settings)
    private let disclosureMotion = PanelDisclosureMotion()
    private let viewportState = PanelViewportState(maxWindowHeight: 760)

    private var statusItem: NSStatusItem!
    private var panel: NativePanelWindow!
    private var panelHost: PanelBackdropHost!
    private var hostingView: TopPinnedHostingView!
    private var cancellables: Set<AnyCancellable> = []
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?

    private var latestMetrics = PanelSizeMetrics(
        bodyNaturalHeight: 200,
        chromeHeight: 78,
        sectionHeights: MenuBarSectionHeights(service: 120, nodes: 140, topology: 264)
    )
    private var lastContentSize = CGSize(width: PanelLayoutMetrics.panelWidth, height: 340)
    private var dismissGeneration = 0

    private lazy var heightAnimator: any PanelHeightAnimating = {
        if #available(macOS 14.0, *) {
            return DisplayLinkPanelHeightAnimator(screen: { [weak self] in self?.panel.screen })
        }
        return TimerPanelHeightAnimator()
    }()

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
        withExtendedLifetime(delegate) {}
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        configurePanel()
        observeStateChanges()
        installEventMonitors()
        monitor.refreshOnLaunch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeEventMonitors()
        monitor.panelDidDisappear()
    }

    // MARK: - Status Item

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.setAccessibilityTitle("EasyTier 状态")
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        statusItem.length = settings.menuBarDisplayMode == .iconOnly
            ? NSStatusItem.squareLength
            : NSStatusItem.variableLength
        button.image = MenuBarIconRenderer.statusImage(for: monitor, settings: settings, button: button)

        // Never assign NSStatusBarButton.toolTip: on macOS 27, AppKit's NSToolTipManager can leave
        // status bar tooltips stuck on screen or jump them to the pointer when updated dynamically.
        button.toolTip = nil
        if monitor.health == .running {
            let avgText = monitor.averageLatencyMS.map { " · 平均延迟 \(Int($0.rounded())) ms" } ?? ""
            button.setAccessibilityTitle("EasyTier：\(monitor.remotePeers.count) 个在线节点\(avgText)")
        } else {
            button.setAccessibilityTitle("EasyTier：\(monitor.health.title)")
        }
    }

    // MARK: - Panel Setup & Palette Sync

    private func currentPalette() -> PanelPalette {
        let effectiveDark: Bool
        switch settings.appearance {
        case .dark:
            effectiveDark = true
        case .light:
            effectiveDark = false
        case .system:
            let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            effectiveDark = match == .darkAqua
        }
        return PanelPalette(
            colorScheme: effectiveDark ? .dark : .light,
            style: settings.panelStyle,
            preset: settings.colorPalette,
            intensity: settings.colorIntensity
        )
    }

    private func configurePanel() {
        let palette = currentPalette()
        let cornerRadius = palette.style.panelRadius

        panel = NativePanelWindow(
            contentRect: NSRect(origin: .zero, size: lastContentSize),
            styleMask: [.titled, .nonactivatingPanel, .utilityWindow, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.stationary, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.appearance = settings.appearance.nsAppearance
        panel.delegate = self

        panelHost = PanelBackdropHost(cornerRadius: cornerRadius, palette: palette)
        panel.contentView = panelHost

        viewportState.maxWindowHeight = availableMaxPanelHeight()

        let content = MenuBarView(
            monitor: monitor,
            settings: settings,
            disclosureMotion: disclosureMotion,
            viewportState: viewportState,
            animatePanelExpansion: { [weak self] request in
                self?.animatePanelExpansion(request)
            },
            onTogglePin: { [weak self] in
                self?.togglePin()
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onMetricsChange: { [weak self] metrics in
                self?.handleMetricsChange(metrics)
            }
        )
        .modifier(PanelContentSizeReader { [weak self] size in
            self?.contentSizeDidChange(size)
        })

        hostingView = TopPinnedHostingView(rootView: AnyView(content))
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = cornerRadius
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        panelHost.setContentView(hostingView)

        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        if fittingSize.width > 1, fittingSize.height > 1 {
            lastContentSize = fittingSize
            panel.setContentSize(fittingSize)
        }
    }

    private func syncBackdropAppearance() {
        let palette = currentPalette()
        let cornerRadius = palette.style.panelRadius
        panel.appearance = settings.appearance.nsAppearance
        hostingView.layer?.cornerRadius = cornerRadius
        panelHost.update(palette: palette, cornerRadius: cornerRadius)
    }

    private func observeStateChanges() {
        Publishers.CombineLatest4(
            monitor.$health,
            monitor.$peers,
            monitor.$totalRxRate,
            monitor.$totalTxRate
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusItem()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            settings.$panelStyle,
            settings.$colorPalette,
            settings.$colorIntensity,
            settings.$appearance
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.syncBackdropAppearance()
            self?.updateStatusItem()
        }
        .store(in: &cancellables)

        settings.$menuBarDisplayMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        DistributedNotificationCenter.default()
            .publisher(for: Notification.Name("AppleInterfaceThemeChangedNotification"))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncBackdropAppearance()
                self?.updateStatusItem()
            }
            .store(in: &cancellables)
    }

    // MARK: - Event Monitors & Pin State

    private func installEventMonitors() {
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self else { return event }

            if event.type == .keyDown, event.keyCode == 53, panel.isVisible, !monitor.isPanelPinned {
                dismissPanel()
                return nil
            }

            guard let button = statusItem.button, event.window == button.window else {
                return event
            }
            if event.modifierFlags.contains(.command) { return event }

            switch event.type {
            case .leftMouseDown:
                togglePanel()
            case .rightMouseDown:
                if !monitor.isPanelPinned {
                    dismissPanel()
                }
                showContextMenu(event, for: button)
            default:
                return event
            }
            return nil
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.monitor.isPanelPinned else { return }
                self.dismissPanel()
            }
        }
    }

    private func removeEventMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }

    private func togglePin() {
        monitor.isPanelPinned.toggle()
        updateWindowPinBehavior()
    }

    private func updateWindowPinBehavior() {
        let pinned = monitor.isPanelPinned
        panel.isMovable = pinned
        panel.isMovableByWindowBackground = pinned
        panel.level = pinned ? .floating : .statusBar
        panel.collectionBehavior = pinned
            ? [.moveToActiveSpace, .fullScreenAuxiliary]
            : [.stationary, .moveToActiveSpace, .fullScreenAuxiliary]

        if pinned {
            statusItem.button?.highlight(false)
            DistributedNotificationCenter.default().post(name: .endMenuTracking, object: nil)
        } else if panel.isVisible {
            statusItem.button?.highlight(true)
            setPanelFrame(size: lastContentSize)
        }
    }

    private func togglePanel() {
        panel.isVisible ? dismissPanel() : showPanel()
    }

    private func showPanel() {
        dismissGeneration &+= 1
        heightAnimator.cancel()
        disclosureMotion.finish()
        viewportState.maxWindowHeight = availableMaxPanelHeight()
        syncBackdropAppearance()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        if fitting.width > 1, fitting.height > 1 {
            lastContentSize = fitting
        }
        if !monitor.isPanelPinned {
            setPanelFrame(size: lastContentSize)
        }
        monitor.panelDidAppear()
        if !monitor.isPanelPinned {
            statusItem.button?.highlight(true)
            DistributedNotificationCenter.default().post(name: .beginMenuTracking, object: nil)
        }

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            self?.panel.makeFirstResponder(nil)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    private func dismissPanel() {
        guard panel?.isVisible == true else { return }
        heightAnimator.cancel()
        disclosureMotion.finish()
        dismissGeneration &+= 1
        let generation = dismissGeneration
        monitor.panelDidDisappear()
        statusItem.button?.highlight(false)
        DistributedNotificationCenter.default().post(name: .endMenuTracking, object: nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, generation == self.dismissGeneration else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        }
    }

    private func openSettings() {
        if !monitor.isPanelPinned {
            dismissPanel()
        }
        SettingsWindowPresenter.open(monitor: monitor, settings: settings)
    }

    // MARK: - Smooth Panel Sizing & Multi-Section Spring Motion

    private func handleMetricsChange(_ metrics: PanelSizeMetrics) {
        latestMetrics = metrics
    }

    private func contentSizeDidChange(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        lastContentSize = size
        guard panel.isVisible else {
            panel.setContentSize(size)
            return
        }

        guard !disclosureMotion.isAnimating,
              !monitor.isExpansionAnimating,
              !heightAnimator.isAnimating else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, panel.isVisible else { return }
            guard !disclosureMotion.isAnimating,
                  !monitor.isExpansionAnimating,
                  !heightAnimator.isAnimating else { return }
            setPanelFrame(size: size)
        }
    }

    private func animatePanelExpansion(_ request: PanelExpansionRequest) {
        guard panel.isVisible else { return }

        let maxHeight = availableMaxPanelHeight()
        viewportState.maxWindowHeight = maxHeight

        let targetWindowHeight = min(maxHeight, max(120, request.targetWindowHeight))
        let startWindowHeight = panel.frame.height

        disclosureMotion.beginTransitions(request.disclosures)

        heightAnimator.animate(
            from: startWindowHeight,
            to: targetWindowHeight,
            onFrame: { [weak self] frameHeight, progress in
                guard let self, self.panel.isVisible else { return }
                self.disclosureMotion.apply(progress: progress)
                self.setPanelFrame(
                    size: CGSize(width: PanelLayoutMetrics.panelWidth, height: max(1, frameHeight)),
                    display: false
                )
            },
            onSettle: { [weak self] in
                self?.completePanelExpansion()
            }
        )
    }

    private func completePanelExpansion() {
        disclosureMotion.finish()
        DispatchQueue.main.async { [weak self] in
            guard let self, panel.isVisible else { return }
            hostingView.layoutSubtreeIfNeeded()
            setPanelFrame(size: lastContentSize)
        }
    }

    private func availableMaxPanelHeight() -> CGFloat {
        if monitor.isPanelPinned {
            let screenHeight = (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 860
            return max(420, screenHeight - 28)
        }
        if let button = statusItem?.button,
           let buttonWindow = button.window,
           let screen = buttonWindow.screen {
            let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let spaceBelow = buttonRect.minY - screen.visibleFrame.minY - 12
            if spaceBelow > 240 {
                return spaceBelow
            }
            return max(420, screen.visibleFrame.height - 48)
        }
        return max(420, (NSScreen.main?.visibleFrame.height ?? 860) - 48)
    }

    private func setPanelFrame(size: CGSize, display: Bool = true) {
        var panelSize = size

        if monitor.isPanelPinned {
            let screen = panel.screen ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
            panelSize.height = min(panelSize.height, visible.height - 20)
            let currentTopY = panel.frame.maxY
            let targetY = max(visible.minY + 6, currentTopY - panelSize.height)
            let targetX = min(max(panel.frame.minX, visible.minX + 6), visible.maxX - panelSize.width - 6)
            let targetFrame = NSRect(origin: NSPoint(x: targetX, y: targetY), size: panelSize)
            if panel.frame != targetFrame {
                panel.setFrame(targetFrame, display: display)
            }
            return
        }

        guard let button = statusItem.button,
              let buttonWindow = button.window,
              let screen = buttonWindow.screen else { return }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRect = buttonWindow.convertToScreen(buttonRectInWindow)
        let visibleFrame = screen.visibleFrame
        panelSize.height = min(panelSize.height, buttonRect.minY - visibleFrame.minY - 10)

        let preferredX = buttonRect.midX - panelSize.width / 2
        let x = min(
            max(preferredX, visibleFrame.minX + 6),
            visibleFrame.maxX - panelSize.width - 6
        )
        let y = buttonRect.minY - panelSize.height - 4
        let targetFrame = NSRect(origin: NSPoint(x: x, y: y), size: panelSize)
        guard panel.frame != targetFrame else { return }
        panel.setFrame(targetFrame, display: display)
    }

    // MARK: - Status Bar Context Menu

    private func showContextMenu(_ event: NSEvent, for button: NSStatusBarButton) {
        let menu = NSMenu(title: "EasyTier")

        let refreshItem = NSMenuItem(title: "刷新状态", action: #selector(refreshFromMenu), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        if let localIP = monitor.localPeer?.cleanIPv4, !localIP.isEmpty {
            let copyItem = NSMenuItem(title: "复制本机 IP (\(localIP))", action: #selector(copyLocalIPFromMenu), keyEquivalent: "c")
            copyItem.target = self
            menu.addItem(copyItem)
        }

        let pinTitle = monitor.isPanelPinned ? "取消钉住悬浮窗" : "钉住为悬浮窗"
        let pinItem = NSMenuItem(title: pinTitle, action: #selector(togglePinFromMenu), keyEquivalent: "p")
        pinItem.target = self
        menu.addItem(pinItem)

        menu.addItem(.separator())

        let styleSubmenu = NSMenu(title: "视觉风格")
        for style in PanelVisualStyle.allCases {
            let item = NSMenuItem(title: style.title, action: #selector(selectStyleFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = settings.panelStyle == style ? .on : .off
            styleSubmenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: "视觉风格", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleSubmenu
        menu.addItem(styleRoot)

        let paletteSubmenu = NSMenu(title: "配色方案")
        for preset in ColorPalettePreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(selectPaletteFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = settings.colorPalette == preset ? .on : .off
            paletteSubmenu.addItem(item)
        }
        let paletteRoot = NSMenuItem(title: "配色方案", action: nil, keyEquivalent: "")
        paletteRoot.submenu = paletteSubmenu
        menu.addItem(paletteRoot)

        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 EasyTier 状态", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    @objc private func refreshFromMenu() {
        monitor.refreshNow()
    }

    @objc private func copyLocalIPFromMenu() {
        if let localIP = monitor.localPeer?.cleanIPv4 {
            monitor.copyToPasteboard(localIP)
        }
    }

    @objc private func togglePinFromMenu() {
        if !panel.isVisible {
            monitor.isPanelPinned = true
            updateWindowPinBehavior()
            showPanel()
        } else {
            togglePin()
        }
    }

    @objc private func selectStyleFromMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let style = PanelVisualStyle(rawValue: raw) {
            settings.panelStyle = style
        }
    }

    @objc private func selectPaletteFromMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let preset = ColorPalettePreset(rawValue: raw) {
            settings.colorPalette = preset
        }
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, !self.monitor.isPanelPinned else { return }
            self.dismissPanel()
        }
    }
}

private final class NativePanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct PanelContentSizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

private struct PanelContentSizeReader: ViewModifier {
    let onChange: (CGSize) -> Void

    func body(content: Content) -> some View {
        content
            .edgesIgnoringSafeArea(.all)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: PanelContentSizePreferenceKey.self, value: geometry.size)
                }
            }
            .onPreferenceChange(PanelContentSizePreferenceKey.self, perform: onChange)
            .fixedSize()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private final class TopPinnedHostingView: NSHostingView<AnyView> {
    override var safeAreaInsets: NSEdgeInsets {
        NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }
    override var safeAreaRect: NSRect { bounds }
}

private extension Notification.Name {
    static let beginMenuTracking = Notification.Name("com.apple.HIToolbox.beginMenuTrackingNotification")
    static let endMenuTracking = Notification.Name("com.apple.HIToolbox.endMenuTrackingNotification")
}
