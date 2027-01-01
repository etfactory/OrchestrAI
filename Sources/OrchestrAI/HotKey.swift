import Carbon.HIToolbox
import Foundation

/// Option+Space 단축키. 손쉬운 사용 권한 없이 어느 앱에서나 쓸 수 있다.
@MainActor
final class HotKey {
    private static let signature: OSType = 0x4F52_4348  // "ORCH"
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// 다른 앱이 이미 쓰는 단축키면 false를 돌려준다. 이 객체는 앱이 끝날 때까지 남아 있어야 한다.
    func register() -> Bool {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }
        let installed = InstallEventHandler(
            GetApplicationEventTarget(), handler, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)
        var reference: EventHotKeyRef?
        let registered = RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(optionKey), EventHotKeyID(signature: Self.signature, id: 1),
            GetApplicationEventTarget(), 0, &reference)
        return installed == noErr && registered == noErr
    }
}
