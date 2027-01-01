import AppKit
import OSLog
import ServiceManagement

/// Starts OrchestrAI with the Mac, so that the menu bar icon is always there.
@MainActor
final class LoginItem: NSObject, NSMenuItemValidation {
    private static let wasSetUpKey = "loginItemWasSetUp"
    /// The copy of the app that was registered, or "" after the user turned it off.
    private static let pathKey = "loginItemPath"
    private static let logger = Logger(subsystem: "local.orchestrai.app", category: "LoginItem")
    private let onProblem: (String) -> Void

    init(onProblem: @escaping (String) -> Void) {
        self.onProblem = onProblem
    }

    /// True when macOS opened the app at login and the user did not ask for a window.
    static var launchedApp: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
            event.eventID == AEEventID(kAEOpenApplication)
        else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    /// Turns it on once. After that the user's choice stands, including one made in System Settings.
    ///
    /// macOS remembers the copy that registered first, such as a build folder, and reports it as not enabled
    /// to every other copy. So the copy in the Applications folder takes over once, whatever the status says.
    func setUp() {
        let path = Bundle.main.bundlePath
        let registeredPath = UserDefaults.standard.string(forKey: Self.pathKey)
        let isFirstLaunch = !UserDefaults.standard.bool(forKey: Self.wasSetUpKey)
        let takesOver = path.hasPrefix("/Applications/") && registeredPath != path && registeredPath != ""
        Self.logger.notice("status \(SMAppService.mainApp.status.rawValue), takes over: \(takesOver)")
        UserDefaults.standard.set(true, forKey: Self.wasSetUpKey)
        guard isFirstLaunch || takesOver else { return }
        Task {
            do {
                try await SMAppService.mainApp.unregister()
            } catch {
                // Expected when nothing was registered yet.
                Self.logger.notice("unregister: \(error.localizedDescription)")
            }
            turnOn()
        }
    }

    func makeMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Mac을 켤 때 자동 실행", action: #selector(toggle), keyEquivalent: "")
        item.target = self
        return item
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        return true
    }

    @objc private func toggle() {
        guard SMAppService.mainApp.status == .enabled else { return turnOn() }
        do {
            try SMAppService.mainApp.unregister()
            UserDefaults.standard.set("", forKey: Self.pathKey)
        } catch {
            onProblem("자동 실행을 끄지 못했습니다. \(error.localizedDescription)")
        }
    }

    private func turnOn() {
        do {
            try SMAppService.mainApp.register()
        } catch where SMAppService.mainApp.status != .requiresApproval {
            return onProblem("자동 실행을 켜지 못했습니다. \(error.localizedDescription)")
        } catch {
            // Waiting for the user's approval, handled below.
        }
        UserDefaults.standard.set(Bundle.main.bundlePath, forKey: Self.pathKey)
        Self.logger.notice("registered, status \(SMAppService.mainApp.status.rawValue)")
        if SMAppService.mainApp.status == .requiresApproval {
            onProblem("시스템 설정 > 일반 > 로그인 항목에서 OrchestrAI를 허용하면 Mac을 켤 때 자동으로 실행됩니다.")
        }
    }
}
