import Foundation

/// 음성 메모에서 찾은 할 일.
public struct MemoTask: Codable, Equatable, Sendable {
    public let title: String
    public let due: Date?
    public let isAllDay: Bool
    /// 미리 알림에 추가했는지.
    public private(set) var isAdded = false

    public init(title: String, due: Date?, isAllDay: Bool) {
        self.title = title
        self.due = due
        self.isAllDay = isAllDay
    }

    public func added() -> MemoTask {
        var copy = self
        copy.isAdded = true
        return copy
    }
}

/// 받아쓰고 정리한 음성 메모.
public struct VoiceMemo: Codable, Equatable, Sendable {
    public let name: String
    public let points: [String]
    public let tasks: [MemoTask]
    public let transcript: String
    /// 정리에서 빠진 부분이 있는지. 받아쓴 글은 언제나 전부 있다.
    public let isPartial: Bool
    /// 정리하지 못한 이유.
    public let problem: String?

    public init(
        name: String, points: [String] = [], tasks: [MemoTask] = [], transcript: String, isPartial: Bool, problem: String? = nil
    ) {
        self.name = name
        self.points = points
        self.tasks = tasks
        self.transcript = transcript
        self.isPartial = isPartial
        self.problem = problem
    }

    func addingTask(at index: Int) -> VoiceMemo {
        let tasks = tasks.enumerated().map { $0 == index ? $1.added() : $1 }
        return VoiceMemo(name: name, points: points, tasks: tasks, transcript: transcript, isPartial: isPartial, problem: problem)
    }
}

/// 받아쓴 글에서 핵심과 할 일을 뽑는다.
public struct MemoOrganizer: Sendable {
    private struct Payload: Decodable {
        struct Item: Decodable {
            let title: String?
            let date: String?
            let time: String?
        }
        let points: [String]?
        let tasks: [Item]?
    }

    private static let requestWords = ["요약", "정리", "할 일", "회의록", "받아"]
    private static let maxTokens = 900
    private static let maxPoints = 15
    private static let maxTasks = 15
    private static let maxLength = 200
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// 정리해 달라는 요청인지. 아니면 받아쓴 글을 보고 질문에 답한다.
    public static func handles(_ request: String) -> Bool {
        !request.contains("?") && requestWords.contains(where: request.contains)
    }

    /// 날짜는 녹음한 날을 기준으로 읽는다. 정리에 실패해도 받아쓴 글은 돌려준다.
    public func organize(
        _ transcript: String, name: String, recordedAt: Date, onProgress: @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> VoiceMemo {
        let parts = DocumentIndex.chunks(of: transcript, maxLength: AttachmentReader.partLength)
        let used = parts.prefix(AttachmentReader.maxParts)
        var found: [Payload] = []
        var problem: String?
        for (index, part) in used.enumerated() {
            try Task.checkCancellation()
            await onProgress(index + 1, used.count)
            do {
                let output = try await model.respond(
                    instructions: Prompts.voiceMemo,
                    prompt: Prompts.voiceMemoRequest(part, recordedAt: recordedAt, calendar: calendar), maxTokens: Self.maxTokens)
                // 중단된 모델은 쓰다 만 답을 돌려줄 수 있다.
                try Task.checkCancellation()
                found.append(try JSONExtractor.decode(Payload.self, from: output))
            } catch {
                try Task.checkCancellation()
                problem = error.localizedDescription
            }
        }
        let points = found.flatMap { $0.points ?? [] }.compactMap { $0.modelValue?.singleLine(maxLength: Self.maxLength).nonBlank }
        let tasks = found.flatMap { $0.tasks ?? [] }.compactMap { task(from: $0, recordedAt: recordedAt) }
        // 나눈 자리가 겹쳐 같은 할 일이 두 번 나올 수 있다.
        let unique = tasks.enumerated().filter { index, task in !tasks[..<index].contains { $0.title == task.title } }.map(\.element)
        return VoiceMemo(
            name: name, points: Array(points.prefix(Self.maxPoints)), tasks: Array(unique.prefix(Self.maxTasks)),
            transcript: transcript, isPartial: found.count < parts.count, problem: problem)
    }

    private func task(from item: Payload.Item, recordedAt: Date) -> MemoTask? {
        guard let title = item.title?.modelValue?.singleLine(maxLength: Self.maxLength).nonBlank else { return nil }
        let due = EventParser(calendar: calendar).due(date: item.date, time: item.time, after: recordedAt)
        return MemoTask(title: title, due: due?.start, isAllDay: due?.isAllDay ?? true)
    }
}

extension ChatLibrary {
    public func memo(in chatID: UUID, _ messageID: UUID) -> VoiceMemo? {
        guard case .memo(let memo) = chat(chatID)?.messages.first(where: { $0.id == messageID })?.content else { return nil }
        return memo
    }

    public func addingMemoTask(at index: Int, in chatID: UUID, _ messageID: UUID) -> ChatLibrary {
        guard let chat = chat(chatID), let memo = memo(in: chatID, messageID) else { return self }
        return saving(chat.replacing(messageID, with: .memo(memo.addingTask(at: index))))
    }
}
