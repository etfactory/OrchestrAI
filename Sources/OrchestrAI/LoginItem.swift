import AppKit
import OSLog
import ServiceManagement

/// 메뉴 막대 아이콘이 늘 있도록 Mac과 함께 OrchestrAI를 시작한다.
@MainActor
final class LoginItem: NSObject, NSMenuItemValidation {
    private static let wasSetUpKey = "loginItemWasSetUp"
    /// 등록된 앱의 위치. 사용자가 끈 뒤에는 "".
    private static let pathKey = "loginItemPath"
    private static let logger = Logger(subsystem: "local.orchestrai.app", category: "LoginItem")
    private let onProblem: (String) -> Void

    init(onProblem: @escaping (String) -> Void) {
        self.onProblem = onProblem
    }

    /// 로그인할 때 macOS가 앱을 열었고 사용자가 창을 요청하지 않았으면 true.
    static var launchedApp: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
            event.eventID == AEEventID(kAEOpenApplication)
        else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    /// 처음 한 번만 켠다. 그 뒤에는 시스템 설정에서 바꾼 것을 포함해 사용자의 선택을 따른다.
    ///
    /// macOS는 빌드 폴더의 앱처럼 처음 등록한 앱을 기억하고, 다른 위치의 앱에는 꺼져 있다고 알린다.
    /// 그래서 응용 프로그램 폴더의 앱은 상태와 관계없이 등록을 한 번 넘겨받는다.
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
                // 아직 등록한 적이 없으면 정상적으로 생기는 오류다.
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
            // 사용자의 허용을 기다리는 상태이며, 아래에서 처리한다.
        }
        UserDefaults.standard.set(Bundle.main.bundlePath, forKey: Self.pathKey)
        Self.logger.notice("registered, status \(SMAppService.mainApp.status.rawValue)")
        if SMAppService.mainApp.status == .requiresApproval {
            onProblem("시스템 설정 > 일반 > 로그인 항목에서 OrchestrAI를 허용하면 Mac을 켤 때 자동으로 실행됩니다.")
        }
    }
}
