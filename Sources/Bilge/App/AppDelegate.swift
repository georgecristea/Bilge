import AppKit
import MacUtilityKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState?
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MUKTheme.brand = MUKBrand(
            name: "Bilge",
            tagline: "See what fills your disk, clean it safely",
            symbol: "internaldrive",
            accent: Color(red: 0.16, green: 0.66, blue: 0.52),
            accentSecondary: Color(red: 0.32, green: 0.80, blue: 0.62))
        let state = AppState()
        appState = state
        statusBar = StatusBarController(appState: state)
    }
}

/// Menu bar icon. Left click opens the popover; right click shows a small menu (log, quit).
@MainActor
final class StatusBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let appState: AppState
    private var outsideClickMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        super.init()
        // Dismissal is handled here (outside click), not `.transient`, which closed the popover on
        // in-popover navigation in ClipVault.
        popover.behavior = .applicationDefined
        popover.contentSize = NSSize(width: MUKTheme.popoverWidth, height: MUKTheme.popoverHeight)
        popover.contentViewController = NSHostingController(rootView: MainPopoverView(appState: appState))
        statusItem.autosaveName = "Bilge"
        if let button = statusItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            button.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: "Bilge")?
                .withSymbolConfiguration(config)
            button.image?.isTemplate = true
            button.action = #selector(clicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            closePopover()
            let menu = NSMenu()
            menu.addItem(withTitle: "Open Bilge", action: #selector(openPopover), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Open Cleanup Log", action: #selector(openLog), keyEquivalent: "l").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Bilge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    @objc private func openPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closePopover() }
        }
    }

    private func closePopover() {
        if let monitor = outsideClickMonitor { NSEvent.removeMonitor(monitor) }
        outsideClickMonitor = nil
        if popover.isShown { popover.performClose(nil) }
    }

    @objc private func openLog() { appState.openLog() }
}
