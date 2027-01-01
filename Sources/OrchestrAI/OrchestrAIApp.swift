import AppKit
import SwiftUI

@main
@MainActor
final class OrchestrAIApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var window: NSWindow?

    static func main() {
        let delegate = OrchestrAIApp()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        popover.contentViewController = NSHostingController(
            rootView: QuickChatView(model: model) { [weak self] in self?.showMainWindow() })
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "gearshape.2", accessibilityDescription: "OrchestrAI")
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item

        let hotKey = HotKey { [weak self] in self?.togglePopover() }
        if !hotKey.register() {
            model.notice = "⌥Space 단축키를 다른 앱이 쓰고 있습니다. 메뉴 막대 아이콘으로 열어 주세요."
        }
        self.hotKey = hotKey
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return false
    }

    /// Without the main window, OrchestrAI lives only in the menu bar.
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func showMainWindow() {
        popover.performClose(nil)
        let window = window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        // The style is final before any content exists, so layout and clicks share one origin.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "OrchestrAI"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentViewController = NSHostingController(rootView: MainView(model: model))
        window.setContentSize(NSSize(width: 1100, height: 720))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }

    @objc private func togglePopover() {
        guard !popover.isShown else { return popover.performClose(nil) }
        guard let button = statusItem?.button else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
