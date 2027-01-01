import Foundation
import Testing
@testable import OrchestrAICore

struct ChatKindTests {
    private func request(_ text: String, project: UUID? = nil) -> Chat {
        Chat(projectID: project).appending(ChatMessage(role: .user, content: .text(text)))
    }

    private let digest = ChatMessage(role: .assistant, content: .digest([], totalCount: 0))

    @Test func firstRequestOfAKindStartsItsChat() {
        let chat = request("메일 정리해줘")
        let (library, id) = ChatLibrary().saving(chat).filing(chat.id, as: .mail)
        #expect(id == chat.id)
        #expect(library.chat(id)?.title == "메일 정리")
    }

    @Test func laterRequestsJoinTheChatOfTheirKind() {
        let (first, second, event) = (request("메일 정리해줘"), request("메일 또 정리해줘"), request("내일 3시 치과"))
        let started = ChatLibrary().saving(first).filing(first.id, as: .mail).library
        let (library, id) = started.saving(second).filing(second.id, as: .mail)
        #expect(id == first.id)
        #expect(library.chats.count == 1)
        #expect(library.chat(id)?.messages.count == 2)
        let (withEvent, eventID) = library.saving(event).filing(event.id, as: .events)
        #expect(eventID == event.id)
        #expect(withEvent.chat(eventID)?.title == "일정")
    }

    @Test func staysInAChatThatIsAlreadyGoing() {
        let mail = request("메일 정리해줘")
        let talk = request("안녕").appending(ChatMessage(role: .assistant, content: .text("안녕하세요")))
            .appending(ChatMessage(role: .user, content: .text("메일 정리해줘")))
        let started = ChatLibrary().saving(mail).filing(mail.id, as: .mail).library.saving(talk)
        let (library, id) = started.filing(talk.id, as: .mail)
        #expect(id == talk.id)
        #expect(library == started)
    }

    @Test func eachProjectHasItsOwn() {
        let project = Project(name: "공장")
        let (outside, inside) = (request("메일"), request("메일", project: project.id))
        let started = ChatLibrary().adding(project).saving(outside).filing(outside.id, as: .mail).library
        let (library, id) = started.saving(inside).filing(inside.id, as: .mail)
        #expect(id == inside.id)
        #expect(library.chats.count == 2)
    }

    @Test func joinsARenamedChatAndKeepsItsName() {
        let (first, second) = (request("메일"), request("메일"))
        let started = ChatLibrary().saving(first).filing(first.id, as: .mail).library.renamingChat(first.id, to: "내 메일")
        let (library, id) = started.saving(second).filing(second.id, as: .mail)
        #expect(id == first.id)
        #expect(library.chat(id)?.title == "내 메일")
    }

    @Test func recognizesChatsFromBeforeKindsExisted() {
        let failure = ChatMessage(role: .assistant, content: .failure("오류"))
        let old = request("메일 정리해줘").appending(failure).appending(digest)
        #expect(old.kind == .mail)
        #expect(old.appending(ChatMessage(role: .assistant, content: .text("답"))).kind == nil)
        #expect(request("안녕").kind == nil)
        #expect(request("메일").appending(failure).kind == nil)
        let new = request("메일 정리해줘")
        #expect(ChatLibrary().saving(old).saving(new).filing(new.id, as: .mail).chatID == old.id)
    }

    @Test func keepsItsKindAfterOtherTalk() throws {
        let chat = request("메일")
        let library = ChatLibrary().saving(chat).filing(chat.id, as: .mail).library
        let talked = library.chat(chat.id)!.appending(ChatMessage(role: .assistant, content: .text("답")))
        #expect(talked.kind == .mail)
        #expect(try JSONDecoder().decode(Chat.self, from: JSONEncoder().encode(talked)).kind == .mail)
    }
}
