import Foundation

/// 문서에서 찾은 부분만 보고 답한다.
public struct DocumentAnswerer: Sendable {
    public static let maxExcerpts = 5
    private static let maxTokens = 800
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    public func answer(
        _ question: String, from excerpts: [DocumentExcerpt], onText: @Sendable (ChatMessage.Content) async -> Void
    ) async throws -> ChatMessage.Content {
        let sources = excerpts.map(\.source).reduce(into: [DocumentSource]()) { if !$0.contains($1) { $0.append($1) } }
        let text = try await model.respond(
            instructions: Prompts.documentAnswer, prompt: Prompts.documentQuestion(question, excerpts: excerpts),
            maxTokens: Self.maxTokens) { await onText(.documents($0, sources: sources)) }
        guard let text = text.nonBlank else { throw AgentError.unreadableResponse }
        return .documents(text, sources: sources)
    }
}
