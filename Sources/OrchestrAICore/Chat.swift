import Foundation

public enum EventStatus: String, Codable, Sendable {
    case pending, saved, dismissed
}

public struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable { case user, assistant }

    public enum Content: Codable, Equatable, Sendable {
        case text(String)
        case event(EventDraft, EventStatus)
        case digest([MailDigestItem], totalCount: Int)
        /// 사용자의 문서를 보고 쓴 답. 문서의 글이 이후 프롬프트에 들어가지 않도록 `text`와 구분한다.
        case documents(String, sources: [DocumentSource])
        /// 받아쓴 음성 메모. 다른 사람의 말이 섞일 수 있어 이후 프롬프트에 넣지 않는다.
        case memo(VoiceMemo)
        case failure(String)
    }

    public let id: UUID
    public let role: Role
    public let content: Content
    public let date: Date

    public init(id: UUID = UUID(), role: Role, content: Content, date: Date = .now) {
        self.id = id
        self.role = role
        self.content = content
        self.date = date
    }
}

public struct Project: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

public struct Chat: Codable, Equatable, Identifiable, Sendable {
    public static let maxTitleLength = 30
    public let id: UUID
    /// 사용자가 정한 이름. 없으면 nil.
    public let name: String?
    public let projectID: UUID?
    public let messages: [ChatMessage]
    let filedKind: ChatKind?

    public init(id: UUID = UUID(), name: String? = nil, projectID: UUID? = nil, messages: [ChatMessage] = []) {
        self.init(id: id, name: name, projectID: projectID, messages: messages, filedKind: nil)
    }

    private init(id: UUID, name: String?, projectID: UUID?, messages: [ChatMessage], filedKind: ChatKind?) {
        self.id = id
        self.name = name
        self.projectID = projectID
        self.messages = messages
        self.filedKind = filedKind
    }

    public var updatedAt: Date { messages.last?.date ?? .distantPast }

    public var title: String {
        if let title = name ?? kind?.title { return title }
        for message in messages where message.role == .user {
            guard case .text(let text) = message.content else { continue }
            let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.count > Self.maxTitleLength ? line.prefix(Self.maxTitleLength) + "…" : line
        }
        return "새 채팅"
    }

    public func appending(_ message: ChatMessage) -> Chat {
        with(messages: messages + [message])
    }

    public func replacing(_ messageID: UUID, with content: ChatMessage.Content) -> Chat {
        with(messages: messages.map {
            $0.id == messageID ? ChatMessage(id: $0.id, role: $0.role, content: content, date: $0.date) : $0
        })
    }

    func moved(to projectID: UUID?) -> Chat {
        with(projectID: .some(projectID))
    }

    /// 프로젝트가 이중 옵셔널인 이유는 nil도 "프로젝트 없음"이라는 실제 값이기 때문이다.
    func with(
        name: String? = nil, projectID: UUID?? = nil, messages: [ChatMessage]? = nil, filedKind: ChatKind? = nil
    ) -> Chat {
        Chat(
            id: id, name: name ?? self.name, projectID: projectID ?? self.projectID, messages: messages ?? self.messages,
            filedKind: filedKind ?? self.filedKind)
    }
}

/// 모든 프로젝트와 채팅, 요약한 메일. 바꿀 때마다 새 값을 돌려준다.
public struct ChatLibrary: Codable, Equatable, Sendable {
    public let projects: [Project]
    public let chats: [Chat]
    /// 채팅을 삭제해도 결정한 내용을 잊지 않도록 채팅과 따로 둔다.
    public let inbox: [InboxItem]
    /// 보낸 메일에서 찾은 약속과, 이미 찾아본 메일의 기록.
    public let promises: [Promise]
    let sentLog: [SentRecord]
    /// 발신자의 중요도를 짐작하는 데 쓰는 사용자의 결정.
    let senderDecisions: [SenderDecision]
    public let plugins: [InstalledPlugin]
    /// 정리할 파일의 제안과 그에 대한 결정.
    public let files: [FileProposal]
    /// 바뀌는지 지켜보는 웹페이지.
    public let watches: [PageWatch]
    /// 커밋 기록으로 만든 작업 리포트. 새것이 앞에 온다.
    public let reports: [WorkReport]
    /// 컨테이너에서 찾은 문제. 새것이 앞에 온다.
    public let containerAlerts: [ContainerAlert]

    public init(projects: [Project] = [], chats: [Chat] = []) {
        self.init(projects: projects, chats: chats, inbox: [], promises: [], sentLog: [], senderDecisions: [], plugins: [], files: [], watches: [], reports: [],
            containerAlerts: [])
    }

    private init(
        projects: [Project], chats: [Chat], inbox: [InboxItem], promises: [Promise], sentLog: [SentRecord],
        senderDecisions: [SenderDecision], plugins: [InstalledPlugin], files: [FileProposal],
        watches: [PageWatch], reports: [WorkReport], containerAlerts: [ContainerAlert]
    ) {
        self.projects = projects
        self.chats = chats
        self.inbox = inbox
        self.promises = promises
        self.sentLog = sentLog
        self.senderDecisions = senderDecisions
        self.plugins = plugins
        self.files = files
        self.watches = watches
        self.reports = reports
        self.containerAlerts = containerAlerts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        projects = try container.decode([Project].self, forKey: .projects)
        chats = try container.decode([Chat].self, forKey: .chats)
        // 아래 항목은 그 기능이 생기기 전에 저장한 파일에는 없다.
        inbox = try container.decodeIfPresent([InboxItem].self, forKey: .inbox) ?? []
        promises = try container.decodeIfPresent([Promise].self, forKey: .promises) ?? []
        sentLog = try container.decodeIfPresent([SentRecord].self, forKey: .sentLog) ?? []
        senderDecisions = try container.decodeIfPresent([SenderDecision].self, forKey: .senderDecisions) ?? []
        plugins = try container.decodeIfPresent([InstalledPlugin].self, forKey: .plugins) ?? []
        files = try container.decodeIfPresent([FileProposal].self, forKey: .files) ?? []
        watches = try container.decodeIfPresent([PageWatch].self, forKey: .watches) ?? []
        reports = try container.decodeIfPresent([WorkReport].self, forKey: .reports) ?? []
        containerAlerts = try container.decodeIfPresent([ContainerAlert].self, forKey: .containerAlerts) ?? []
    }

    func with(
        projects: [Project]? = nil, chats: [Chat]? = nil, inbox: [InboxItem]? = nil, promises: [Promise]? = nil,
        sentLog: [SentRecord]? = nil, senderDecisions: [SenderDecision]? = nil,
        plugins: [InstalledPlugin]? = nil, files: [FileProposal]? = nil, watches: [PageWatch]? = nil,
        reports: [WorkReport]? = nil, containerAlerts: [ContainerAlert]? = nil
    ) -> ChatLibrary {
        ChatLibrary(
            projects: projects ?? self.projects, chats: chats ?? self.chats, inbox: inbox ?? self.inbox,
            promises: promises ?? self.promises, sentLog: sentLog ?? self.sentLog,
            senderDecisions: senderDecisions ?? self.senderDecisions, plugins: plugins ?? self.plugins,
            files: files ?? self.files, watches: watches ?? self.watches,
            reports: reports ?? self.reports, containerAlerts: containerAlerts ?? self.containerAlerts)
    }

    public func chat(_ id: UUID) -> Chat? { chats.first { $0.id == id } }

    public func chats(in projectID: UUID?) -> [Chat] {
        chats.filter { $0.projectID == projectID }.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func adding(_ project: Project) -> ChatLibrary {
        with(projects: projects + [project])
    }

    public func renamingProject(_ id: UUID, to name: String) -> ChatLibrary {
        with(projects: projects.map { $0.id == id ? Project(id: id, name: name) : $0 })
    }

    /// 프로젝트만 지운다. 안에 있던 채팅은 프로젝트 밖에 남는다.
    public func removingProject(_ id: UUID) -> ChatLibrary {
        with(
            projects: projects.filter { $0.id != id },
            chats: chats.map { $0.projectID == id ? $0.moved(to: nil) : $0 })
    }

    public func saving(_ chat: Chat) -> ChatLibrary {
        let isKnown = chats.contains { $0.id == chat.id }
        return with(chats: isKnown ? chats.map { $0.id == chat.id ? chat : $0 } : chats + [chat])
    }

    public func renamingChat(_ id: UUID, to name: String) -> ChatLibrary {
        with(chats: chats.map { $0.id == id ? $0.with(name: name) : $0 })
    }

    public func movingChat(_ id: UUID, to projectID: UUID?) -> ChatLibrary {
        with(chats: chats.map { $0.id == id ? $0.moved(to: projectID) : $0 })
    }

    public func removingChat(_ id: UUID) -> ChatLibrary {
        with(chats: chats.filter { $0.id != id })
    }
}
