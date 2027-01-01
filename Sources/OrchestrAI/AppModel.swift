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
        /// 지금까지 쓴 답. 끝나거나 멈추면 채팅에 들어간다.
        var partial: ChatMessage?
    }

    /// 같은 종류의 채팅으로 옮겨 간 요청. 열려 있는 화면이 따라갈 수 있게 한다.
    struct ChatMove: Equatable {
        let from: UUID
        let to: UUID
    }

    private(set) var library = ChatLibrary()
    /// 진행 중인 요청. 모델은 한 번에 하나만 답한다.
    private(set) var activity: Activity?
    private var savingEvents: Set<EventLocation> = []
    private(set) var lastMove: ChatMove?
    var notice: String?
    /// 메인 창에 보이는 것.
    var selection: MainView.Selection? = .newChat(projectID: nil)
    /// 메뉴 막대 창에 보이는 것. 알림에서 승인함을 열 수 있도록 여기에 둔다.
    var quickTab = QuickChatView.Tab.chat
    /// 메뉴 막대 창을 연 횟수. 열 때마다 승인함을 새로 그리는 데 쓴다.
    var quickOpenCount = 0

    /// 승인함에 넣을 메일을 요약하는 작업. `activity`의 요청이 오면 언제나 양보한다.
    var mailTask: Task<Void, Never>?
    var mailStatus: String?
    var mailProblem: String?
    var lastMailCheck: Date?
    /// 1분에 한 번 움직인다.
    var clock = Date.now
    var isAutomatic = UserDefaults.standard.bool(forKey: AppModel.automaticKey) {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    let alerts = AlertSettings()
    let notifier = Notifier()
    private static let automaticKey = "summarizesMailAutomatically"

    private var task: Task<Void, Never>?
    private let store: ChatStore
    /// 저장된 채팅을 읽거나 따로 옮겨 두지 못하면 false. 이때는 저장하지 않아 기존 파일을 덮어쓰지 않는다.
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

    /// 요청을 보내고 그 요청이 속한 채팅을 돌려준다. 필요하면 채팅을 새로 만든다.
    func send(_ text: String, in chatID: UUID?, projectID: UUID? = nil) -> UUID? {
        guard activity == nil, text.nonBlank != nil else { return nil }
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
                // 그사이 채팅이 삭제되었을 수 있지만, 다른 곳에 있는 같은 일정에는 결과를 알려야 한다.
                if let mail {
                    commit(library.settlingEvents(of: mail, with: EventProposal(draft: draft, status: .saved)))
                }
            } catch {
                notice = error.localizedDescription
            }
            savingEvents = savingEvents.subtracting([location])
        }
    }

    /// 같은 메일의 일정을 다른 요약에서 저장하는 중일 때도 true.
    func isSaving(_ location: EventLocation) -> Bool {
        savingEvents.contains { $0 == location || ($0.mailID != nil && $0.mailID == location.mailID) }
    }

    /// 일정 초안. 이미 저장했거나 취소했거나 저장하는 중이면 nil.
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

    /// 이제 그 요청을 담고 있는 채팅을 돌려준다.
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

    /// 도중에 멈춘 결과도 쓸모가 있다. 예를 들어 그때까지 요약한 메일이 그렇다.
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

    /// 이 요약을 쓰는 동안 예전 요약에서 일정을 저장했을 수 있다.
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
