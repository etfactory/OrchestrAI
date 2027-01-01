import AppKit
import SwiftUI

@main
@MainActor
final class OrchestrAIApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let menuBarIconHeight: CGFloat = 14
    private let model = AppModel()
    private let popover = NSPopover()
    private lazy var loginItem = LoginItem { [model] in model.notice = $0 }
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var window: NSWindow?

    static func main() {
        let delegate = OrchestrAIApp()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isLoginLaunch = LoginItem.launchedApp
        NSApp.mainMenu = MainMenu.make(loginItem: loginItem.makeMenuItem())
        popover.contentViewController = NSHostingController(
            rootView: QuickChatView(model: model) { [weak self] in self?.showMainWindow() })
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Self.menuBarIcon()
        item.button?.target = self
        item.button?.action = #selector(clickStatusItem)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "클릭: 채팅 (⌥Space) · 오른쪽 클릭: 메인 창"
        statusItem = item

        let hotKey = HotKey { [weak self] in self?.togglePopover() }
        if !hotKey.register() {
            model.notice = "⌥Space 단축키를 다른 앱이 쓰고 있습니다. 메뉴 막대 아이콘으로 열어 주세요."
        }
        self.hotKey = hotKey
        loginItem.setUp()
        showWaitingCount()
        model.startAutomation()
        // At login only the menu bar icon appears.
        if !isLoginLaunch { showMainWindow() }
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

    /// Shows the number of waiting mails next to the icon, and again after every change.
    private func showWaitingCount() {
        let count = withObservationTracking {
            model.waitingCount
        } onChange: { [weak self] in
            Task { @MainActor in self?.showWaitingCount() }
        }
        statusItem?.button?.title = count > 0 ? " \(count)" : ""
        statusItem?.button?.imagePosition = count > 0 ? .imageLeading : .imageOnly
    }

    /// The letters of the app icon. As a template, macOS colors them to suit the menu bar.
    private static func menuBarIcon() -> NSImage? {
        guard let file = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
            let image = NSImage(contentsOf: file), image.size.height > 0
        else { return NSImage(systemSymbolName: "gearshape.2", accessibilityDescription: "OrchestrAI") }
        image.size = NSSize(width: menuBarIconHeight * image.size.width / image.size.height, height: menuBarIconHeight)
        image.isTemplate = true
        image.accessibilityDescription = "OrchestrAI"
        return image
    }

    /// A left click opens the small chat, a right click the main window.
    @objc private func clickStatusItem() {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        isRightClick ? showMainWindow() : togglePopover()
    }

    private func togglePopover() {
        guard !popover.isShown else { return popover.performClose(nil) }
        guard let button = statusItem?.button else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
