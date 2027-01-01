import Foundation

/// What the Mac is doing right now.
public struct MacConditions: Sendable {
    let isOnPower: Bool
    let idleSeconds: TimeInterval
    let isMailOpen: Bool
    /// Hot, or saving energy.
    let isStrained: Bool

    public init(isOnPower: Bool, idleSeconds: TimeInterval, isMailOpen: Bool, isStrained: Bool) {
        self.isOnPower = isOnPower
        self.idleSeconds = idleSeconds
        self.isMailOpen = isMailOpen
        self.isStrained = isStrained
    }
}

/// When new mail may be summarized without being asked. The model needs a lot of memory and power,
/// so it only works while nobody is using the Mac. Mail must be open, because reading would open it.
public enum AutomationRule {
    public static let interval: TimeInterval = 10 * 60
    static let minIdleSeconds: TimeInterval = 2 * 60

    public static func allowsWork(_ mac: MacConditions) -> Bool {
        mac.isOnPower && mac.isMailOpen && !mac.isStrained && mac.idleSeconds >= minIdleSeconds
    }

    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        lastCheck.map { now.timeIntervalSince($0) >= interval } ?? true
    }
}
