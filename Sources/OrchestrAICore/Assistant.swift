import Foundation

/// 입력한 요청을 의도로 바꾼다. 실제로 실행하지는 않는다.
public struct Assistant: Sendable {
    private static let maxIntentTokens = 200
    private static let maxReplyTokens = 1_500
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// 그때까지 쓴 답으로 `onReply`를 부른다. 일정과 메일 요청은 완성된 뒤에만 돌려준다.
    public func interpret(
        _ request: String, history: [ChatMessage] = [], now: Date, onReply: @Sendable (String) async -> Void = { _ in }
    ) async throws -> AgentIntent {
        guard let request = request.nonBlank else { throw AgentError.emptyRequest }
        let prompt = Prompts.request(request, history: history, now: now, calendar: calendar)
        let output = try await model.respond(
            instructions: Prompts.intent(now: now, calendar: calendar), prompt: prompt, maxTokens: Self.maxIntentTokens)
        switch try IntentParser(calendar: calendar).parse(output) {
        case .addEvent(let draft): return .addEvent(draft)
        case .summarizeMail: return .summarizeMail
        case .searchDocuments(let words): return .searchDocuments(words.isEmpty ? [request] : words)
        case .reply: return .reply(try await reply(to: prompt, onReply: onReply))
        }
    }

    /// 긴 답이 JSON을 깨뜨리지 않도록 일반 글로 따로 요청한다.
    private func reply(to prompt: String, onReply: @Sendable (String) async -> Void) async throws -> String {
        try Task.checkCancellation()
        let output = try await model.respond(
            instructions: Prompts.reply, prompt: prompt, maxTokens: Self.maxReplyTokens, onText: onReply)
        guard let text = output.nonBlank else { throw AgentError.unreadableResponse }
        return text
    }
}
