import Foundation

/// 앱이 메일 도우미와 대화하는 방법.
@objc public protocol MailReading {
    /// 메일을 JSON으로 답하거나, 무엇이 잘못되었는지 설명한다.
    func readRecentMail(reply: @escaping @Sendable (Data?, String?) -> Void)
}

public enum MailReader {
    public static let serviceName = "local.orchestrai.app.MailReader"
}
