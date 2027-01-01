import Foundation
import Testing
@testable import OrchestrAICore

struct ChatLibraryTests {
    private func chat(_ text: String, project: UUID? = nil, day: Int = 1) -> Chat {
        Chat(projectID: project).appending(ChatMessage(role: .user, content: .text(text), date: Fixture.date(2027, 1, day)))
    }

    @Test func titlesChatFromFirstUserMessage() {
        let titled = chat("  내일 일정\n추가해줘  ").appending(ChatMessage(role: .user, content: .text("두 번째")))
        #expect(titled.title == "내일 일정 추가해줘")
        #expect(chat(String(repeating: "가", count: 100)).title.count == Chat.maxTitleLength + 1)
    }

    @Test func listsNewestChatFirstWithinProject() {
        let project = Project(name: "공장")
        let library = ChatLibrary().adding(project)
            .saving(chat("오래된", project: project.id, day: 1))
            .saving(chat("최근", project: project.id, day: 2))
            .saving(chat("미분류", day: 3))
        #expect(library.chats(in: project.id).map(\.title) == ["최근", "오래된"])
        #expect(library.chats(in: nil).map(\.title) == ["미분류"])
    }

    @Test func savingExistingChatReplacesIt() {
        let original = chat("질문")
        let library = ChatLibrary().saving(original).saving(original.appending(ChatMessage(role: .assistant, content: .text("답"))))
        #expect(library.chats.count == 1)
        #expect(library.chat(original.id)?.messages.count == 2)
    }

    @Test func removingProjectKeepsItsChats() {
        let project = Project(name: "공장")
        let library = ChatLibrary().adding(project).saving(chat("질문", project: project.id)).removingProject(project.id)
        #expect(library.projects.isEmpty)
        #expect(library.chats(in: nil).count == 1)
    }

    @Test func movesRenamesAndRemoves() {
        let project = Project(name: "이전")
        let item = chat("질문")
        let library = ChatLibrary().adding(project).saving(item)
            .renamingProject(project.id, to: "새 이름").movingChat(item.id, to: project.id)
        #expect(library.projects.map(\.name) == ["새 이름"])
        #expect(library.chats(in: project.id).count == 1)
        #expect(library.removingChat(item.id).chats.isEmpty)
    }

    @Test func keepsChosenChatNameThroughLaterChanges() {
        let project = Project(name: "공장")
        let item = chat("질문")
        let message = ChatMessage(role: .assistant, content: .text("답"))
        let renamed = ChatLibrary().adding(project).saving(item).renamingChat(item.id, to: "새 이름")
        #expect(renamed.chat(item.id)?.title == "새 이름")
        #expect(renamed.chat(item.id)?.updatedAt == item.updatedAt)
        let changed = renamed.chat(item.id)!.appending(message).replacing(message.id, with: .text("고친 답"))
        let library = renamed.saving(changed).movingChat(item.id, to: project.id).removingProject(project.id)
        #expect(library.chat(item.id)?.title == "새 이름")
    }

    @Test func readsChatsSavedBeforeTheyCouldBeRenamed() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","messages":[]}"#
        #expect(try JSONDecoder().decode(Chat.self, from: Data(json.utf8)).title == "새 채팅")
    }

    @Test func updatesEventStatusInPlace() {
        let draft = EventDraft(title: "치과", start: .now, end: .now, isAllDay: false, location: nil)
        let message = ChatMessage(role: .assistant, content: .event(draft, .pending))
        let updated = Chat().appending(message).replacing(message.id, with: .event(draft, .saved))
        #expect(updated.messages.map(\.content) == [.event(draft, .saved)])
    }
}

struct ChatStoreTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "orchestrai-\(UUID().uuidString)/library.json")

    @Test func startsEmptyThenRestoresSavedLibrary() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ChatStore(file: file)
        #expect(try store.load() == ChatLibrary())
        let library = ChatLibrary().adding(Project(name: "공장"))
        try store.save(library)
        #expect(try store.load() == library)
    }

    @Test func keepsCopyOfUnreadableFile() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: file)
        #expect(throws: ChatStoreError.self) { try ChatStore(file: file).load() }
        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backups[0]) == Data("broken".utf8))
    }
}

struct TranscriptTests {
    @Test func includesRecentTextButNeverMailContent() {
        let item = MailDigestItem(id: "1", sender: "a@example.com", subject: "비밀 제목", receivedAt: .now, status: .high, summary: "비밀 요약", action: nil)
        let history = [
            ChatMessage(role: .user, content: .text("메일 정리해줘")),
            ChatMessage(role: .assistant, content: .digest([item], totalCount: 1)),
        ]
        let prompt = Prompts.request("고마워", history: history, now: Fixture.date(2027, 1, 2), calendar: Fixture.calendar)
        #expect(prompt.contains("메일 정리해줘"))
        #expect(prompt.contains("고마워"))
        #expect(!prompt.contains("비밀"))
    }

    @Test func describesProposedEventForFollowUps() {
        let draft = EventDraft(title: "치과", start: Fixture.date(2027, 1, 3, 15), end: Fixture.date(2027, 1, 3, 16), isAllDay: false, location: nil)
        let prompt = Prompts.request("4시로 바꿔줘", history: [ChatMessage(role: .assistant, content: .event(draft, .pending))], now: Fixture.date(2027, 1, 2), calendar: Fixture.calendar)
        #expect(prompt.contains("치과, 2027-01-03 (일) 15:00"))
    }
}

struct FactorySceneTests {
    @Test func loopsSeamlessly() {
        #expect(FactoryScene.blocks(at: 0) == FactoryScene.blocks(at: FactoryScene.loopLength))
        #expect(FactoryScene.blocks(at: 0) != FactoryScene.blocks(at: 1))
    }

    @Test func staysInsideCanvas() {
        for tick in 0..<FactoryScene.loopLength {
            for block in FactoryScene.blocks(at: tick) {
                #expect(block.x >= 0 && block.y >= 0 && block.width > 0 && block.height > 0)
                #expect(block.x + block.width <= FactoryScene.width && block.y + block.height <= FactoryScene.height)
            }
        }
    }
}
