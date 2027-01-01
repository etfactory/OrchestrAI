import AppKit

/// The standard shortcuts (copy, paste, close, quit) only work when a main menu exists.
@MainActor
enum MainMenu {
    static func make(loginItem: NSMenuItem) -> NSMenu {
        let menu = NSMenu()
        add("OrchestrAI", to: menu, items: [
            loginItem,
            .separator(),
            NSMenuItem(title: "OrchestrAI 종료", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        ])
        add("편집", to: menu, items: [
            NSMenuItem(title: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z"),
            NSMenuItem(title: "오려두기", action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: "복사", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "붙여넣기", action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: "모두 선택", action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        add("윈도우", to: menu, items: [
            NSMenuItem(title: "닫기", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            NSMenuItem(title: "최소화", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m"),
        ])
        return menu
    }

    private static func add(_ title: String, to menu: NSMenu, items: [NSMenuItem]) {
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }
}
