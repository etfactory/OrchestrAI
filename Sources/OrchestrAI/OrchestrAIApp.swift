import AppKit
import SwiftUI

@main
@MainActor
final class OrchestrAIApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private static let menuBarIconHeight: CGFloat = 14
    private let model = AppModel()
    private let popover = NSPopover()
    private lazy var loginItem = LoginItem { [model] in model.notice = $0 }
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var window: NSWindow?
    /// 다듬을 글을 고르던 앱.
    private var previousApp: NSRunningApplication?

    static func main() {
        let delegate = OrchestrAIApp()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.notifier.onOpen = { [weak self] id in
            // 브리핑, Mac 상태, Docker 문제는 한 페이지로 보여 주므로 작은 창이 아니라 메인 창에서 연다.
            let page: Feature? = [AppModel.briefingID, AppModel.healthID].contains(id)
                ? .today : id.hasPrefix(AppModel.dockerID) ? .docker : nil
            if let page {
                self?.model.selection = .feature(page)
                self?.showMainWindow()
                return
            }
            self?.model.quickTab = .inbox
            self?.showPopover()
        }
        model.notifier.start()
        let isLoginLaunch = LoginItem.launchedApp
        NSApp.mainMenu = MainMenu.make(
            settings: menuItem("설정…", #selector(openSettings), key: ","), loginItem: loginItem.makeMenuItem(),
            fileItems: [
                menuItem("백업 내보내기…", #selector(exportBackup)), menuItem("백업 가져오기…", #selector(importBackup)),
            ])
        popover.contentViewController = NSHostingController(
            rootView: QuickChatView(model: model) { [weak self] in
                self?.showMainWindow()
            } goBack: { [weak self] in
                self?.returnToPreviousApp()
            })
        NSApp.servicesProvider = self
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
        // 로그인할 때는 메뉴 막대 아이콘만, 알림을 눌러 실행했을 때는 작은 창만 나타난다.
        let isAlertLaunch = notification.userInfo?[NSApplication.launchUserNotificationUserInfoKey] != nil
        // 다른 앱의 서비스 메뉴에서 실행했을 때도 마찬가지다.
        let isServiceLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == false
        if !isLoginLaunch, !isAlertLaunch, !isServiceLaunch { showMainWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return false
    }

    /// 메인 창이 없으면 OrchestrAI는 메뉴 막대에만 있다.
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

    private func menuItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    /// 메인 창에 다른 창이 붙어 있으면 백업 창을 띄울 수 없다.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { window?.attachedSheet == nil }

    @objc private func openSettings() {
        model.selection = .settings
        showMainWindow()
    }

    @objc private func exportBackup() {
        showMainWindow()
        model.startExport()
    }

    @objc private func importBackup() {
        showMainWindow()
        model.startRestore()
    }

    private func makeWindow() -> NSWindow {
        // 내용을 넣기 전에 창 모양을 확정해, 배치와 클릭이 같은 기준점을 쓰게 한다.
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

    /// 기다리는 메일 수를 아이콘 옆에 보여 주고, 바뀔 때마다 다시 그린다.
    private func showWaitingCount() {
        let count = withObservationTracking {
            model.waitingCount
        } onChange: { [weak self] in
            Task { @MainActor in self?.showWaitingCount() }
        }
        statusItem?.button?.title = count > 0 ? " \(count)" : ""
        statusItem?.button?.imagePosition = count > 0 ? .imageLeading : .imageOnly
    }

    /// 앱 아이콘의 글자 부분. 템플릿 이미지라서 macOS가 메뉴 막대에 맞는 색을 입힌다.
    private static func menuBarIcon() -> NSImage? {
        guard let file = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
            let image = NSImage(contentsOf: file), image.size.height > 0
        else { return NSImage(systemSymbolName: "gearshape.2", accessibilityDescription: "OrchestrAI") }
        image.size = NSSize(width: menuBarIconHeight * image.size.width / image.size.height, height: menuBarIconHeight)
        image.isTemplate = true
        image.accessibilityDescription = "OrchestrAI"
        return image
    }

    /// 왼쪽 클릭은 작은 창을, 오른쪽 클릭은 메인 창을 연다.
    @objc private func clickStatusItem() {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        isRightClick ? showMainWindow() : togglePopover()
    }

    /// 다른 앱에서 글을 고르고 오른쪽 클릭 > 서비스에서 부른다. 이름은 Info.plist의 NSMessage와 같아야 한다.
    @objc func polishText(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pasteboard.string(forType: .string) else {
            error.pointee = "고른 글을 읽지 못했습니다."
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        model.openPolish(text)
        showPopover()
    }

    private func returnToPreviousApp() {
        popover.performClose(nil)
        previousApp?.activate()
        previousApp = nil
    }

    private func togglePopover() {
        // 직접 열었으면 전에 글을 고르던 앱으로 돌아갈 이유가 없다.
        previousApp = nil
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    private func showPopover() {
        guard !popover.isShown, let button = statusItem?.button else { return }
        model.quickOpenCount += 1
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
