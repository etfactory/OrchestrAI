import Carbon.HIToolbox
import Foundation

/// Option+Space, available system-wide without the Accessibility permission.
@MainActor
final class HotKey {
    private static let signature: OSType = 0x4F52_4348  // "ORCH"
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// Returns false when the shortcut is already taken. The object must outlive the app.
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
