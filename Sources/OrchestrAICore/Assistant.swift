import Foundation

/// Turns a typed request into an intent. It never carries the intent out.
public struct Assistant: Sendable {
    private static let maxIntentTokens = 200
    private static let maxReplyTokens = 1_500
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// Calls `onReply` with the reply written so far. Events and mail requests are only returned when complete.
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
        case .reply: return .reply(try await reply(to: prompt, onReply: onReply))
        }
    }

    /// A separate plain-text call, so a long answer cannot break the JSON.
    private func reply(to prompt: String, onReply: @Sendable (String) async -> Void) async throws -> String {
        try Task.checkCancellation()
        let output = try await model.respond(
            instructions: Prompts.reply, prompt: prompt, maxTokens: Self.maxReplyTokens, onText: onReply)
        guard let text = output.nonBlank else { throw AgentError.unreadableResponse }
        return text
    }
}
