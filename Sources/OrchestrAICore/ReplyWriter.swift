import Foundation

/// 받은 메일의 답장 초안을 쓴다. 보내는 기능은 없고, 결과는 사용자가 고쳐서 복사할 글일 뿐이다.
public struct ReplyWriter: Sendable {
    private static let maxTokens = 600
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// `direction`은 사용자가 원하는 답이며 비어 있어도 된다.
    public func write(
        to mail: MailMessage, direction: String, onText: @Sendable (String) async -> Void
    ) async throws -> String {
        let output = try await model.respond(
            instructions: Prompts.mailReply,
            prompt: Prompts.mailReplyRequest(mail, direction: direction, calendar: calendar),
            maxTokens: Self.maxTokens, onText: onText)
        guard let text = output.nonBlank else { throw AgentError.unreadableResponse }
        return text
    }
}
