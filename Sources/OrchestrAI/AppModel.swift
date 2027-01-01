import Foundation
import OrchestrAICore
import OrchestrAILLM
import Observation

@MainActor
@Observable
final class AppModel {
    struct Activity {
        let chatID: UUID
        let status: String
    }

    private(set) var library = ChatLibrary()
    /// The one request in progress. The model answers one request at a time.
    private(set) var activity: Activity?
    private(set) var savingEvents: Set<UUID> = []
    var notice: String?

    private var task: Task<Void, Never>?
    private let store: ChatStore
    /// False when the saved chats could not be read or set aside, so that they are never overwritten.
    private var canStore = true
    private let engine = GemmaEngine()
    private let calendar = Calendar(identifier: .gregorian)
    private let calendarService = CalendarService()
    private let mailService = MailService()

    init() {
        store = ChatStore(file: URL.applicationSupportDirectory.appending(path: "OrchestrAI/library.json"))
        do {
            library = try store.load()
        } catch let error as ChatStoreError {
            notice = error.localizedDescription
        } catch {
            canStore = false
            notice = "저장된 대화를 열 수 없습니다. 기존 대화를 지키기 위해 이번에는 대화를 저장하지 않습니다.\n\(error.localizedDescription)"
        }
    }

    // MARK: Chat

    /// Sends a request and returns the chat it belongs to, creating one when needed.
    func send(_ text: String, in chatID: UUID?, projectID: UUID? = nil) -> UUID? {
        guard activity == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let chat = chatID.flatMap(library.chat) ?? Chat(projectID: projectID)
        let history = chat.messages
        commit(library.saving(chat.appending(ChatMessage(role: .user, content: .text(text)))))

        activity = Activity(chatID: chat.id, status: "생각하는 중…")
        task = Task {
            let content: ChatMessage.Content
            do {
                content = try await answer(text, history: history, chatID: chat.id)
            } catch {
                content = .failure(error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            append(content, to: chat.id)
            activity = nil
        }
        return chat.id
    }

    func cancel() {
        task?.cancel()
        task = nil
        if let activity { append(.text("요청을 취소했습니다."), to: activity.chatID) }
        activity = nil
    }

    // MARK: Events

    func edit(_ draft: EventDraft, messageID: UUID, chatID: UUID) {
        guard pendingEvent(messageID, in: chatID) != nil else { return }
        update(messageID, in: chatID, with: .event(draft, .pending))
    }

    func dismissEvent(messageID: UUID, chatID: UUID) {
        guard let draft = pendingEvent(messageID, in: chatID) else { return }
        update(messageID, in: chatID, with: .event(draft, .dismissed))
    }

    func saveEvent(messageID: UUID, chatID: UUID) {
        guard let draft = pendingEvent(messageID, in: chatID), draft.isValid else { return }
        savingEvents = savingEvents.union([messageID])
        Task {
            do {
                try await calendarService.add(draft)
                update(messageID, in: chatID, with: .event(draft, .saved))
            } catch {
                notice = error.localizedDescription
            }
            savingEvents = savingEvents.subtracting([messageID])
        }
    }

    /// The draft, unless it is already saved, dismissed, or being saved.
    private func pendingEvent(_ messageID: UUID, in chatID: UUID) -> EventDraft? {
        guard !savingEvents.contains(messageID),
            case .event(let draft, .pending) = library.chat(chatID)?.messages.first(where: { $0.id == messageID })?.content
        else { return nil }
        return draft
    }

    // MARK: Requests

    private func answer(_ text: String, history: [ChatMessage], chatID: UUID) async throws -> ChatMessage.Content {
        let assistant = Assistant(model: engine, calendar: calendar)
        switch try await assistant.interpret(text, history: history, now: .now) {
        case .addEvent(let draft): return .event(draft, .pending)
        case .reply(let reply): return .text(reply)
        case .summarizeMail: return try await digestMail(chatID: chatID)
        }
    }

    private func digestMail(chatID: UUID) async throws -> ChatMessage.Content {
        try Task.checkCancellation()
        activity = Activity(chatID: chatID, status: "메일을 읽는 중…")
        let batch = try await mailService.recentMessages()
        try Task.checkCancellation()
        guard !batch.messages.isEmpty else { return .text("최근 24시간 동안 받은 메일이 없습니다.") }

        let count = batch.messages.count
        activity = Activity(chatID: chatID, status: "메일 요약 중… 0/\(count)")
        let items = try await MailDigester(model: engine).digest(batch.messages) { done in
            await self.showProgress("메일 요약 중… \(done)/\(count)", chatID: chatID)
        }
        return .digest(items, totalCount: batch.totalCount)
    }

    private func showProgress(_ status: String, chatID: UUID) {
        guard !Task.isCancelled else { return }
        activity = Activity(chatID: chatID, status: status)
    }

    private func append(_ content: ChatMessage.Content, to chatID: UUID) {
        guard let chat = library.chat(chatID) else { return }
        commit(library.saving(chat.appending(ChatMessage(role: .assistant, content: content))))
    }

    private func update(_ messageID: UUID, in chatID: UUID, with content: ChatMessage.Content) {
        guard let chat = library.chat(chatID) else { return }
        commit(library.saving(chat.replacing(messageID, with: content)))
    }

    // MARK: Library

    func addProject(named name: String) { commit(library.adding(Project(name: name))) }
    func renameProject(_ id: UUID, to name: String) { commit(library.renamingProject(id, to: name)) }
    func removeProject(_ id: UUID) { commit(library.removingProject(id)) }
    func moveChat(_ id: UUID, to projectID: UUID?) { commit(library.movingChat(id, to: projectID)) }

    func removeChat(_ id: UUID) {
        if activity?.chatID == id { cancel() }
        commit(library.removingChat(id))
    }

    private func commit(_ updated: ChatLibrary) {
        library = updated
        guard canStore else { return }
        do {
            try store.save(updated)
        } catch {
            notice = "대화를 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }
}
