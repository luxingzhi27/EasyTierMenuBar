import AppKit
import Combine
import SwiftUI

@MainActor
enum SettingsWindowPresenter {
    private static var window: NSWindow?
    private static var appearanceCancellable: AnyCancellable?

    static func open(monitor: ServiceMonitor, settings: AppSettings) {
        if let existing = window {
            existing.appearance = settings.appearance.nsAppearance
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let width: CGFloat = 680
        let height: CGFloat = 640

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "EasyTier 状态偏好设置"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.toolbar = NSToolbar(identifier: "EasyTierSettingsToolbar")
        win.toolbarStyle = .unified
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: width, height: 500)
        win.maxSize = NSSize(width: width, height: 960)
        win.appearance = settings.appearance.nsAppearance

        let rootView = SettingsRootView(monitor: monitor, settings: settings)
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []

        let containerController = NSViewController()
        let containerView = NSView()
        containerController.view = containerView
        containerController.addChild(hostingController)
        hostingController.view.frame = containerView.bounds
        hostingController.view.autoresizingMask = [.width, .height]
        containerView.addSubview(hostingController.view)
        win.contentViewController = containerController

        let delegate = WindowCloseDelegate {
            appearanceCancellable?.cancel()
            appearanceCancellable = nil
            window?.contentViewController = nil
            window?.contentView = nil
            window = nil
        }
        objc_setAssociatedObject(win, &delegateAssociationKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        win.delegate = delegate

        appearanceCancellable = settings.$appearance
            .receive(on: RunLoop.main)
            .sink { [weak win] pref in
                win?.appearance = pref.nsAppearance
            }

        win.center()
        window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private var delegateAssociationKey: UInt8 = 0

private final class WindowCloseDelegate: NSObject, NSWindowDelegate {
    let onClose: () -> Void
    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }
    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
