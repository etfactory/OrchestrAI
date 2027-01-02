import Foundation
import OrchestrAICore
import OrchestrAILLM
import Observation

@MainActor
@Observable
final class AppModel {
    struct Activity {
        /// 채팅이 아니라 답장 초안을 쓰는 중이면 nil.
        let chatID: UUID?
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
    /// 대화가 저장되지 않는 이유. 저장할 수 있으면 nil.
    private(set) var storageProblem: String?
    /// 백업을 만들거나 되살리는 창. 닫혀 있으면 nil.
    var backupPrompt: BackupPrompt?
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
    /// 파일을 살펴보는 작업. 메일과 마찬가지로 `activity`에 양보한다.
    var fileTask: Task<Void, Never>?
    var fileStatus: String?
    var fileProblem: String?
    var lastFileCheck: Date?
    var movingFiles: Set<UUID> = []
    /// 정리할 폴더에 이미 있는 하위 폴더.
    var tidySubfolders: [String] = []
    var uncheckedFileCount = 0
    let tidyFolder = ChosenFolders(key: "tidyFolder")
    /// 바뀐 페이지를 판단하는 작업. 이것도 `activity`에 양보한다.
    var watchTask: Task<Void, Never>?
    var watchStatus: String?
    var checkingWatches: Set<UUID> = []
    /// 컨테이너 문제를 살펴보는 작업. 이것도 `activity`에 양보한다.
    var dockerTask: Task<Void, Never>?
    var dockerStatus: String?
    var dockerProblem: String?
    var dockerHistory = DockerHistory()
    var containers: [ContainerStatus] = []
    var isCheckingDocker = false
    var lastDockerCheck: Date?
    /// 모델을 쓰는 자동 작업. 모두 `activity`에 양보한다.
    var backgroundTasks: [Task<Void, Never>] { [mailTask, fileTask, watchTask, reportTask, dockerTask].compactMap(\.self) }
    /// 모델은 한 번에 한 가지 일만 한다.
    var isModelBusy: Bool { activity != nil || !backgroundTasks.isEmpty }
    /// 1분에 한 번 움직인다.
    var clock = Date.now
    var isAutomatic = UserDefaults.standard.bool(forKey: AppModel.automaticKey) {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    let alerts = AlertSettings()
    /// 너무 많아서 읽지 못한 보낸 메일의 수.
    var skippedSentCount = 0
    let notifier = Notifier()
    /// 지금 하고 있는 일. 쉬고 있으면 nil.
    var workStatus: String? { libraryWork ?? documentStatus }
    /// 끝나면 `library`를 바꾸는 일. 문서는 따로 저장하므로 여기에 들지 않는다.
    var libraryWork: String? { activity?.status ?? mailStatus ?? fileStatus ?? watchStatus ?? reportStatus ?? dockerStatus ?? pageStatus }
    private var pageStatus: String? {
        if !refreshingPlugins.isEmpty { return "플러그인 읽는 중…" }
        return checkingWatches.isEmpty ? nil : "페이지 확인하는 중…"
    }
    var refreshingPlugins: Set<String> = []
    /// 마지막에 줄을 선 페이지 읽기.
    var pageQueue: Task<Void, Never>?
    let captureFolders = ChosenFolders(key: "captureFolders")
    let documentFolders = ChosenFolders(key: "documentFolders")
    /// 문서 폴더에서 읽은 글.
    var documents = DocumentIndex()
    var isDocumentsLoaded = false
    /// `documents`가 저장된 파일과 다르면 true.
    var hasUnsavedDocuments = false
    var unreadFolders: Set<String> = []
    /// 지금 읽는 폴더. 폴더를 빼면 멈춘다.
    var folderReading: (id: String, task: Task<[IndexedDocument], any Error>)?
    var documentTask: Task<Void, Never>?
    var documentStatus: String?
    var documentProblems: [String: String] = [:]
    var lastDocumentCheck: Date?
    /// 1분마다 살펴본 디스크와 메모리.
    var macStatus: MacStatus?
    let display = DisplaySettings()
    let repositories = ChosenFolders(key: "repositories")
    var reportProblem: String?
    /// 작업 리포트를 쓰는 작업. 이것도 `activity`에 양보한다.
    var reportTask: Task<Void, Never>?
    var reportStatus: String?
    /// 오늘과 내일의 캘린더 일정. 읽을 권한이 없으면 nil.
    var calendarEvents: [EventDraft]?
    var outside = OutsideReport()
    var outsideDate: Date?
    var outsideTask: Task<Void, Never>?
    /// 메일 번호별 답장 초안.
    var replies: [String: ReplyDraft] = [:]
    private static let automaticKey = "summarizesMailAutomatically"

    private var task: Task<Void, Never>?
    /// 저장된 채팅을 열지 못하면 nil. 이때는 저장하지 않아 기존 파일을 덮어쓰지 않는다.
    private var store: ChatStore?
    private static let libraryFile = URL.applicationSupportDirectory.appending(path: "OrchestrAI/library.json")
    let engine = GemmaEngine()
    let calendar = Calendar(identifier: .gregorian)
    let calendarService = CalendarService()
    let reminderService = ReminderService()
    /// 오늘까지가 기한인 미리 알림. 권한이 없으면 nil.
    var reminders: [ReminderDraft]?
    var addingReminders: Set<String> = []
    var polish = PolishDraft()
    let mailService = MailService()

    init() {
        openLibrary()
        workOnDocuments()
    }

    /// 저장된 대화를 연다. 열지 못하면 이유를 남겨, 저장되지 않는 동안 화면에 계속 보이게 한다.
    func openLibrary() {
        let file = Self.libraryFile
        do {
            let opened = ChatStore(file: file, key: try LibraryKey.load(mayCreate: !ChatStore.isEncrypted(file)))
            do {
                library = try opened.load()
            } catch let error as ChatStoreError where error != .wrongKey {
                // 읽지 못한 파일은 따로 옮겨 두었으므로 새로 시작해도 된다.
                notice = error.localizedDescription
            }
            store = opened
            storageProblem = nil
        } catch {
            storageProblem = """
                \(error.localizedDescription)
                기존 대화는 그대로 있습니다. 새로 시작하려면 앱을 끄고 이 파일을 다른 곳으로 옮기세요: \(file.path)
                """
        }
    }

    /// 모든 기록을 백업의 내용으로 바꾼다. 저장하지 못하면 지금 기록을 그대로 둔다.
    func restore(_ restored: ChatLibrary) throws {
        // 하던 일이 끝나면서 되살린 기록에 예전 결과를 섞지 않게 한다.
        guard libraryWork == nil, savingEvents.isEmpty, movingFiles.isEmpty else { throw BackupError.busy }
        let target = try store ?? ChatStore(file: Self.libraryFile, key: LibraryKey.load(mayCreate: true))
        try target.replaceKeepingCopy(with: restored)
        store = target
        storageProblem = nil
        // 카드가 사라진 플러그인이 사진 폴더를 계속 차지하지 않게 한다.
        library.plugins.map(\.id).filter { id in !restored.plugins.contains { $0.id == id } }
            .forEach(captureFolders.forget)
        library = restored
        replies = [:]
        selection = .newChat(projectID: nil)
    }

    // MARK: Chat

    /// 요청을 보내고 그 요청이 속한 채팅을 돌려준다. 필요하면 채팅을 새로 만든다.
    func send(_ text: String, in chatID: UUID?, projectID: UUID? = nil, attachment: URL? = nil) -> UUID? {
        guard activity == nil, text.nonBlank != nil else { return nil }
        let chat = chatID.flatMap(library.chat) ?? Chat(projectID: projectID)
        let history = chat.messages
        commit(library.saving(chat.appending(ChatMessage(role: .user, content: .text(text)))))

        run(Activity(chatID: chat.id, status: "생각하는 중…")) { [self] in
            do {
                let content = if let attachment {
                    try await answerAboutAttachment(attachment, request: text, chatID: chat.id)
                } else {
                    try await answer(text, history: history, chatID: chat.id)
                }
                guard !Task.isCancelled else { return }
                append(content, to: activity?.chatID ?? chat.id, id: activity?.partial?.id)
            } catch {
                guard !Task.isCancelled else { return }
                keepPartialAnswer()
                append(.failure(error.localizedDescription), to: activity?.chatID ?? chat.id)
            }
        }
        return chat.id
    }

    /// 모델을 쓰는 요청 하나를 시작한다. 진행 중이던 자동 작업은 멈춘 뒤에 시작한다.
    func run(_ initial: Activity, _ work: @escaping @MainActor () async -> Void) {
        activity = initial
        let paused = backgroundTasks
        paused.forEach { $0.cancel() }
        // 방금 취소한 요청이 모델에서 완전히 빠진 뒤에 시작한다.
        let previous = task
        task = Task {
            await previous?.value
            for task in paused { await task.value }
            await work()
            // 취소된 요청은 cancel()이 이미 정리했고, 그사이 새 요청이 시작되었을 수 있다.
            guard !Task.isCancelled else { return }
            activity = nil
        }
    }

    func cancel() {
        task?.cancel()
        keepPartialAnswer()
        if let chatID = activity?.chatID { append(.text("요청을 취소했습니다."), to: chatID) }
        replies = replies.mapValues {
            var reply = $0
            reply.stop()
            return reply
        }
        polish.stop()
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
                readCalendar()
                setEvent(draft, .saved, at: location)
                // 그사이 채팅이 삭제되었을 수 있지만, 다른 곳에 있는 같은 일정에는 결과를 알려야 한다.
                if let mail {
                    commit(library.settlingEvents(of: mail, with: EventProposal(draft: draft, status: .saved)))
                    learnHandled(mail)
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
        case .searchDocuments(let words):
            try Task.checkCancellation()
            return try await answerFromDocuments(text, words: words, chatID: chatID)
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
        let batch = try await mailService.messages(from: .received)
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

    func show(_ content: ChatMessage.Content, status: String, chatID: UUID) {
        guard !Task.isCancelled else { return }
        let partial = ChatMessage(id: activity?.partial?.id ?? UUID(), role: .assistant, content: content)
        activity = Activity(chatID: chatID, status: status, partial: partial)
    }

    func setStatus(_ status: String, chatID: UUID) {
        guard !Task.isCancelled else { return }
        activity = Activity(chatID: chatID, status: status, partial: activity?.partial)
    }

    /// 도중에 멈춘 결과도 쓸모가 있다. 예를 들어 그때까지 요약한 메일이 그렇다.
    private func keepPartialAnswer() {
        guard let chatID = activity?.chatID, let partial = activity?.partial else { return }
        append(partial.content, to: chatID, id: partial.id)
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
        guard let store else { return }
        do {
            try store.save(updated)
        } catch {
            notice = "대화를 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }
}
