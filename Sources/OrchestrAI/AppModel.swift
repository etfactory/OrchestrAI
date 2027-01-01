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
        /// The answer so far. It joins the chat once it is finished or stopped.
        var partial: ChatMessage?
    }

    /// A request that joined the chat of its kind, so that open views can follow it.
    struct ChatMove: Equatable {
        let from: UUID
        let to: UUID
    }

    private(set) var library = ChatLibrary()
    /// The one request in progress. The model answers one request at a time.
    private(set) var activity: Activity?
    private var savingEvents: Set<EventLocation> = []
    private(set) var lastMove: ChatMove?
    var notice: String?
    /// What the main window shows. Kept here so that the small chat window can open the inbox.
    var selection: MainView.Selection? = .newChat(projectID: nil)

    /// The mail being summarized for the inbox. It always gives way to a request in `activity`.
    var mailTask: Task<Void, Never>?
    var mailStatus: String?
    var mailProblem: String?
    var lastMailCheck: Date?
    /// Moves once a minute.
    var clock = Date.now
    var isAutomatic = UserDefaults.standard.bool(forKey: AppModel.automaticKey) {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    private static let automaticKey = "summarizesMailAutomatically"

    private var task: Task<Void, Never>?
    private let store: ChatStore
    /// False when the saved chats could not be read or set aside, so that they are never overwritten.
    private var canStore = true
    let engine = GemmaEngine()
    let calendar = Calendar(identifier: .gregorian)
    private let calendarService = CalendarService()
    let mailService = MailService()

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
        let pausedMail = mailTask
        pausedMail?.cancel()
        task = Task {
            await pausedMail?.value
            do {
                let content = try await answer(text, history: history, chatID: chat.id)
                guard !Task.isCancelled else { return }
                append(content, to: activity?.chatID ?? chat.id, id: activity?.partial?.id)
            } catch {
                guard !Task.isCancelled else { return }
                keepPartialAnswer()
                append(.failure(error.localizedDescription), to: activity?.chatID ?? chat.id)
            }
            activity = nil
        }
        return chat.id
    }

    func cancel() {
        task?.cancel()
        task = nil
        keepPartialAnswer()
        if let activity { append(.text("요청을 취소했습니다."), to: activity.chatID) }
        activity = nil
    }

    // MARK: Events

    func edit(_ draft: EventDraft, at location: EventLocation) {
        guard pendingDraft(at: location) != nil else { return }
        setEvent(draft, .pending, at: location)
    }

    func dismissEvent(at location: EventLocation) {
        guard let draft = pendingDraft(at: location) else { return }
        setEvent(draft, .dismissed, at: location)
    }

    func saveEvent(at location: EventLocation) {
        guard let draft = pendingDraft(at: location), draft.isValid else { return }
        savingEvents = savingEvents.union([location])
        let mail = library.mail(at: location)
        Task {
            do {
                try await calendarService.add(draft)
                setEvent(draft, .saved, at: location)
                // The chat may have been deleted meanwhile; its other copies must still know.
                if let mail {
                    commit(library.settlingEvents(of: mail, with: EventProposal(draft: draft, status: .saved)))
                }
            } catch {
                notice = error.localizedDescription
            }
            savingEvents = savingEvents.subtracting([location])
        }
    }

    /// Also true while the same mail's event is being saved from another digest.
    func isSaving(_ location: EventLocation) -> Bool {
        savingEvents.contains { $0 == location || ($0.mailID != nil && $0.mailID == location.mailID) }
    }

    /// The draft, unless it is already saved, dismissed, or being saved.
    private func pendingDraft(at location: EventLocation) -> EventDraft? {
        guard !isSaving(location), let event = library.event(at: location), event.status == .pending
        else { return nil }
        return event.draft
    }

    private func setEvent(_ draft: EventDraft, _ status: EventStatus, at location: EventLocation) {
        commit(library.replacingEvent(at: location, with: EventProposal(draft: draft, status: status)))
    }

    // MARK: Requests

    private func answer(_ text: String, history: [ChatMessage], chatID: UUID) async throws -> ChatMessage.Content {
        let assistant = Assistant(model: engine, calendar: calendar)
        let intent = try await assistant.interpret(text, history: history, now: .now) { reply in
            await self.show(.text(reply), status: "답변을 쓰는 중…", chatID: chatID)
        }
        switch intent {
        case .addEvent(let draft):
            try Task.checkCancellation()
            file(chatID, as: .events)
            return .event(draft, .pending)
        case .reply(let reply): return .text(reply)
        case .summarizeMail:
            try Task.checkCancellation()
            return try await digestMail(chatID: file(chatID, as: .mail))
        }
    }

    /// Returns the chat that now holds the request.
    @discardableResult
    private func file(_ chatID: UUID, as kind: ChatKind) -> UUID {
        let (updated, home) = library.filing(chatID, as: kind)
        guard updated != library else { return home }
        commit(updated)
        guard home != chatID else { return home }
        activity = activity.map { Activity(chatID: home, status: $0.status, partial: $0.partial) }
        if selection == .chat(chatID) { selection = .chat(home) }
        lastMove = ChatMove(from: chatID, to: home)
        return home
    }

    private func digestMail(chatID: UUID) async throws -> ChatMessage.Content {
        try Task.checkCancellation()
        activity = Activity(chatID: chatID, status: "메일을 읽는 중…")
        let batch = try await mailService.recentMessages()
        try Task.checkCancellation()
        guard !batch.messages.isEmpty else { return .text("최근 24시간 동안 받은 메일이 없습니다.") }

        let count = batch.messages.count
        activity = Activity(chatID: chatID, status: "메일 요약 중… 0/\(count)")
        let items = try await MailDigester(model: engine, calendar: calendar).digest(
            batch.messages, reusing: library.digestedMail, now: .now
        ) { items in
            await self.show(
                .digest(items, totalCount: batch.totalCount), status: "메일 요약 중… \(items.count)/\(count)", chatID: chatID)
        }
        return .digest(items, totalCount: batch.totalCount)
    }

    private func show(_ content: ChatMessage.Content, status: String, chatID: UUID) {
        guard !Task.isCancelled else { return }
        let partial = ChatMessage(id: activity?.partial?.id ?? UUID(), role: .assistant, content: content)
        activity = Activity(chatID: chatID, status: status, partial: partial)
    }

    /// Work that was stopped halfway is still useful, such as the mail summarized so far.
    private func keepPartialAnswer() {
        guard let activity, let partial = activity.partial else { return }
        append(partial.content, to: activity.chatID, id: partial.id)
    }

    private func append(_ content: ChatMessage.Content, to chatID: UUID, id: UUID? = nil) {
        guard let chat = library.chat(chatID) else { return }
        let content = settled(content)
        let updated = library.saving(chat.appending(ChatMessage(id: id ?? UUID(), role: .assistant, content: content)))
        guard case .digest(let items, _) = content else { return commit(updated) }
        commit(updated.receiving(items, now: .now))
    }

    /// An event may have been saved from an older digest while this one was being written.
    private func settled(_ content: ChatMessage.Content) -> ChatMessage.Content {
        guard case .digest(let items, let totalCount) = content else { return content }
        return .digest(library.carryingOverEvents(to: items), totalCount: totalCount)
    }

    // MARK: Library

    func addProject(named name: String) { commit(library.adding(Project(name: name))) }
    func renameProject(_ id: UUID, to name: String) { commit(library.renamingProject(id, to: name)) }
    func removeProject(_ id: UUID) { commit(library.removingProject(id)) }
    func renameChat(_ id: UUID, to name: String) { commit(library.renamingChat(id, to: name)) }
    func moveChat(_ id: UUID, to projectID: UUID?) { commit(library.movingChat(id, to: projectID)) }

    func removeChat(_ id: UUID) {
        if activity?.chatID == id { cancel() }
        commit(library.removingChat(id))
    }

    func commit(_ updated: ChatLibrary) {
        library = updated
        guard canStore else { return }
        do {
            try store.save(updated)
        } catch {
            notice = "대화를 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }
}
