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
    /// The name the user chose, if any.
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
        Chat(id: id, name: name, projectID: projectID, messages: messages, filedKind: filedKind)
    }

    func renamed(to name: String) -> Chat {
        Chat(id: id, name: name, projectID: projectID, messages: messages, filedKind: filedKind)
    }

    func with(messages: [ChatMessage]? = nil, filedKind: ChatKind? = nil) -> Chat {
        Chat(
            id: id, name: name, projectID: projectID, messages: messages ?? self.messages,
            filedKind: filedKind ?? self.filedKind)
    }
}

/// Every project, chat, and summarized mail. Each change returns a new library.
public struct ChatLibrary: Codable, Equatable, Sendable {
    public let projects: [Project]
    public let chats: [Chat]
    /// Kept apart from the chats, so that deleting a chat does not forget what was decided.
    public let inbox: [InboxItem]

    public init(projects: [Project] = [], chats: [Chat] = [], inbox: [InboxItem] = []) {
        self.projects = projects
        self.chats = chats
        self.inbox = inbox
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        projects = try container.decode([Project].self, forKey: .projects)
        chats = try container.decode([Chat].self, forKey: .chats)
        // Missing in libraries saved before the inbox existed.
        inbox = try container.decodeIfPresent([InboxItem].self, forKey: .inbox) ?? []
    }

    func with(projects: [Project]? = nil, chats: [Chat]? = nil, inbox: [InboxItem]? = nil) -> ChatLibrary {
        ChatLibrary(projects: projects ?? self.projects, chats: chats ?? self.chats, inbox: inbox ?? self.inbox)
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

    /// Removes the project only. Its chats stay, outside any project.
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
        with(chats: chats.map { $0.id == id ? $0.renamed(to: name) : $0 })
    }

    public func movingChat(_ id: UUID, to projectID: UUID?) -> ChatLibrary {
        with(chats: chats.map { $0.id == id ? $0.moved(to: projectID) : $0 })
    }

    public func removingChat(_ id: UUID) -> ChatLibrary {
        with(chats: chats.filter { $0.id != id })
    }
}
