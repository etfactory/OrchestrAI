import Foundation

/// 사용자가 채팅에 놓은 문서 하나를 읽고 요약하거나 질문에 답한다.
public struct AttachmentReader: Sendable {
    /// 한 번에 읽는 글자 수. 더 긴 문서는 나누어 메모한 뒤 합친다.
    static let partLength = 6_000
    static let maxParts = 8
    private static let excerptThreshold = 3_000
    /// 일부만 보고는 답할 수 없는 요청.
    private static let wholeDocumentWords = ["요약", "정리", "핵심", "전체", "모두", "번역", "줄여", "내용"]
    private static let maxNoteTokens = 400
    private static let maxAnswerTokens = 1_000
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    @concurrent
    public static func text(of file: URL) async throws -> String {
        try DocumentReader.text(of: file)
    }

    public func answer(
        _ request: String, text: String, name: String, onProgress: @Sendable (String) async -> Void,
        onText: @Sendable (ChatMessage.Content) async -> Void
    ) async throws -> ChatMessage.Content {
        let found = Self.excerpts(for: request, in: text)
        if !found.isEmpty {
            let answer = try await write(request, material: found.joined(separator: "\n---\n"), name: name) { content in
                // 전체를 읽는 도중에 멈췄을 때 "찾지 못했다"는 말이 답으로 남지 않게 한다.
                guard case .documents(let text, _) = content, !Prompts.notInDocument.hasPrefix(text),
                    !text.contains(Prompts.notInDocument)
                else { return }
                await onText(content)
            }
            guard case .documents(let text, _) = answer, text.contains(Prompts.notInDocument) else { return answer }
        }
        let parts = DocumentIndex.chunks(of: text, maxLength: Self.partLength)
        let isCut = parts.count > Self.maxParts
        let material = parts.count <= 1 ? text : try await notes(request, parts: Array(parts.prefix(Self.maxParts)), onProgress: onProgress)
        let answer = try await write(request, material: material, name: name, onText: onText)
        guard isCut, case .documents(let text, let sources) = answer else { return answer }
        return .documents(
            text + "\n\n문서가 길어 앞부분 약 \((Self.partLength * Self.maxParts).formatted())자만 읽었습니다.", sources: sources)
    }

    /// 긴 문서에 대한 질문이면 관련된 부분만 먼저 본다. 전체를 읽으면 몇십 초가 걸린다.
    private static func excerpts(for request: String, in text: String) -> [String] {
        guard text.count > excerptThreshold, !wholeDocumentWords.contains(where: request.contains) else { return [] }
        let document = IndexedDocument(
            source: DocumentSource(folder: nil, path: ""), stamp: FileStamp(nil), chunks: DocumentIndex.chunks(of: text), error: nil)
        return DocumentIndex(documents: [document]).search([request], limit: DocumentAnswerer.maxExcerpts).map(\.text)
    }

    private func write(
        _ request: String, material: String, name: String, onText: @Sendable (ChatMessage.Content) async -> Void
    ) async throws -> ChatMessage.Content {
        let sources = [DocumentSource(folder: nil, path: name)]
        let output = try await model.respond(
            instructions: Prompts.attachment, prompt: Prompts.attachmentRequest(request, material: material),
            maxTokens: Self.maxAnswerTokens) { await onText(.documents($0, sources: sources)) }
        guard let answer = output.nonBlank else { throw AgentError.unreadableResponse }
        return .documents(answer, sources: sources)
    }

    private func notes(
        _ request: String, parts: [String], onProgress: @Sendable (String) async -> Void
    ) async throws -> String {
        var notes: [String] = []
        for (index, part) in parts.enumerated() {
            try Task.checkCancellation()
            await onProgress("문서를 읽는 중… \(index + 1)/\(parts.count)")
            notes.append(try await model.respond(
                instructions: Prompts.attachmentNotes, prompt: Prompts.attachmentRequest(request, material: part),
                maxTokens: Self.maxNoteTokens))
        }
        return notes.joined(separator: "\n\n")
    }
}
