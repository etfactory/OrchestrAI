import Foundation

/// How the app talks to its mail helper.
@objc public protocol MailReading {
    /// Replies with the mail as JSON, or with a description of what went wrong.
    func readRecentMail(reply: @escaping @Sendable (Data?, String?) -> Void)
}

public enum MailReader {
    public static let serviceName = "local.orchestrai.app.MailReader"
}
