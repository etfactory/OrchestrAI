import Foundation

/// 지금 Mac의 상태.
public struct MacConditions: Sendable {
    let isOnPower: Bool
    public let idleSeconds: TimeInterval
    let isMailOpen: Bool
    /// 발열이 심하거나 저전력 모드인 상태.
    public let isStrained: Bool

    public init(isOnPower: Bool, idleSeconds: TimeInterval, isMailOpen: Bool, isStrained: Bool) {
        self.isOnPower = isOnPower
        self.idleSeconds = idleSeconds
        self.isMailOpen = isMailOpen
        self.isStrained = isStrained
    }
}

/// 요청 없이 새 메일을 요약해도 되는 조건. 모델은 메모리와 전력을 많이 쓰므로
/// 아무도 Mac을 쓰지 않을 때만 일한다. 메일을 읽으면 Mail이 열리므로, 이미 열려 있어야 한다.
public enum AutomationRule {
    public static let interval: TimeInterval = 10 * 60
    static let minIdleSeconds: TimeInterval = 2 * 60

    public static func allowsWork(_ mac: MacConditions) -> Bool {
        allowsMorningWork(mac) && allowsIdleWork(mac)
    }

    /// Mail이 필요 없는 일의 조건.
    public static func allowsIdleWork(_ mac: MacConditions) -> Bool {
        mac.isOnPower && !mac.isStrained && mac.idleSeconds >= minIdleSeconds
    }

    /// 아침 브리핑은 Mac을 쓰는 중에도 밀린 메일을 정리할 수 있다.
    public static func allowsMorningWork(_ mac: MacConditions) -> Bool {
        mac.isOnPower && mac.isMailOpen && !mac.isStrained
    }

    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        lastCheck.map { now.timeIntervalSince($0) >= interval } ?? true
    }
}
