import Foundation

enum PolishError: LocalizedError {
    case empty, tooLong

    var errorDescription: String? {
        switch self {
        case .empty: "다듬을 글이 없습니다."
        case .tooLong: "글이 너무 깁니다. \(TextPolisher.maxLength.formatted())자까지 다듬을 수 있습니다."
        }
    }
}

/// 사용자가 고른 글을 다듬는다. 결과는 사용자가 복사할 글일 뿐이고, 원래 글은 건드리지 않는다.
public struct TextPolisher: Sendable {
    public enum Style: String, CaseIterable, Sendable {
        case polish, short, polite, easy

        public var title: String {
            switch self {
            case .polish: "자연스럽게"
            case .short: "짧게"
            case .polite: "정중하게"
            case .easy: "쉽게"
            }
        }

        var request: String {
            switch self {
            case .polish: "맞춤법과 띄어쓰기를 고치고, 어색한 문장을 자연스럽게 다듬어 주세요. 말투와 길이는 그대로 두세요."
            case .short: "핵심만 남겨 절반 정도 길이로 줄여 주세요. 말투는 그대로 두세요."
            case .polite: "업무에서 쓰는 정중한 존댓말로 바꿔 주세요. 지나치게 길게 늘이지 마세요."
            case .easy: "누구나 바로 이해할 수 있게 쉬운 말과 짧은 문장으로 바꿔 주세요."
            }
        }
    }

    static let maxLength = 3_000
    private static let maxTokens = 3_000
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    public func polish(_ text: String, as style: Style, onText: @Sendable (String) async -> Void) async throws -> String {
        guard let text = text.nonBlank else { throw PolishError.empty }
        guard text.count <= Self.maxLength else { throw PolishError.tooLong }
        let output = try await model.respond(
            instructions: Prompts.polish, prompt: Prompts.polishRequest(text, as: style), maxTokens: Self.maxTokens, onText: onText)
        guard let polished = output.nonBlank else { throw AgentError.unreadableResponse }
        return polished
    }
}
