import Foundation
import Testing
@testable import OrchestrAICore

struct MailEventExtractionTests {
    private let now = Fixture.date(2027, 1, 2, 9)

    private func event(_ json: String) async throws -> MailDigestItem {
        let output = #"{"importance":"high","summary":"요약","action":null,"event":\#(json)}"#
        let digester = MailDigester(model: ScriptedModel([.success(output)]), calendar: Fixture.calendar)
        return try await digester.digest([Fixture.mail()], now: now) { _ in }[0]
    }

    @Test func proposesPendingEventFromMail() async throws {
        let item = try await event(#"{"title":"면접","date":"2027-01-06","start":"14:00","end":null,"location":"본사"}"#)
        let draft = EventDraft(
            title: "면접", start: Fixture.date(2027, 1, 6, 14), end: Fixture.date(2027, 1, 6, 15), isAllDay: false, location: "본사")
        #expect(item.event == EventProposal(draft: draft, status: .pending))
    }

    @Test(arguments: ["null", #""없음""#, "{}", #"{"title":"회의","date":"다음 주"}"#, #"{"title":3,"date":"2027-01-06"}"#])
    func keepsSummaryWhenEventIsMissingOrUnreadable(_ json: String) async throws {
        let item = try await event(json)
        #expect(item.event == nil)
        #expect(item.status == .high)
        #expect(item.summary == "요약")
    }

    @Test func dropsEventsThatAreAlreadyOver() async throws {
        #expect(try await event(#"{"title":"어제 행사","date":"2027-01-01"}"#).event == nil)
        #expect(try await event(#"{"title":"아침 회의","date":"2027-01-02","start":"07:00"}"#).event == nil)
    }

    @Test(arguments: ["null", "없음"])
    func treatsPlaceholderFieldsAsMissing(_ text: String) async throws {
        let json = #"{"title":"행사","date":"2027-01-06","start":"\#(text)","end":"\#(text)","location":"\#(text)"}"#
        let draft = try #require(try await event(json).event?.draft)
        #expect(draft.isAllDay)
        #expect(draft.location == nil)
    }

    @Test func cleansAndShortensTextWrittenByStrangers() async throws {
        let long = String(repeating: "가", count: 300)
        let json = #"{"title":"면\u202E접\n안내","date":"2027-01-06","location":"\#(long) https://evil.example"}"#
        let draft = try #require(try await event(json).event?.draft)
        #expect(draft.title == "면접 안내")
        #expect(draft.location?.count == MailDigester.maxEventTextLength)
    }

    @Test func keepsAllDayEventOfToday() async throws {
        #expect(try await event(#"{"title":"제출 마감","date":"2027-01-02"}"#).event?.draft.isAllDay == true)
    }

    @Test func resolvesRelativeDatesFromTheDayTheMailArrived() {
        let text = Prompts.mailInstructions(receivedAt: Fixture.date(2027, 1, 1, 23), calendar: Fixture.calendar)
        #expect(text.contains("2027-01-02 (토) 내일"))
    }
}

struct MailEventLibraryTests {
    private let draft = EventDraft(
        title: "면접", start: Fixture.date(2027, 1, 6, 14), end: Fixture.date(2027, 1, 6, 15), isAllDay: false, location: nil)

    private func item(_ id: String, _ status: EventStatus?) -> MailDigestItem {
        MailDigestItem(
            id: id, sender: "a@example.com", subject: "제목", receivedAt: Fixture.date(2027, 1, 2), status: .high,
            summary: "요약", action: nil, event: status.map { EventProposal(draft: draft, status: $0) })
    }

    private func library(_ content: ChatMessage.Content) -> (ChatLibrary, chatID: UUID, messageID: UUID) {
        let message = ChatMessage(role: .assistant, content: content)
        let chat = Chat().appending(message)
        return (ChatLibrary().saving(chat), chat.id, message.id)
    }

    @Test func replacesOnlyTheEventOfTheGivenMail() {
        let (library, chatID, messageID) = library(.digest([item("1", .pending), item("2", .pending)], totalCount: 5))
        let location = EventLocation(chatID: chatID, messageID: messageID, mailID: "2")
        let updated = library.replacingEvent(at: location, with: EventProposal(draft: draft, status: .saved))
        #expect(updated.event(at: location)?.status == .saved)
        #expect(updated.chat(chatID)?.messages[0].content == .digest([item("1", .pending), item("2", .saved)], totalCount: 5))
    }

    @Test(arguments: [EventStatus.saved, .dismissed])
    func appliesDecisionToEveryDigestOfTheSameMail(_ status: EventStatus) {
        let messages = (0..<2).map { _ in
            ChatMessage(role: .assistant, content: .digest([item("1", .pending), item("2", .pending)], totalCount: 2))
        }
        let chats = messages.map { Chat().appending($0) }
        let library = chats.reduce(ChatLibrary()) { $0.saving($1) }
        let updated = library.replacingEvent(
            at: EventLocation(chatID: chats[1].id, messageID: messages[1].id, mailID: "1"),
            with: EventProposal(draft: draft, status: status))
        #expect(updated.chats.map(\.messages[0].content)
            == Array(repeating: .digest([item("1", status), item("2", .pending)], totalCount: 2), count: 2))
    }

    @Test func replacesEventTypedInChat() {
        let (library, chatID, messageID) = library(.event(draft, .pending))
        let location = EventLocation(chatID: chatID, messageID: messageID)
        let updated = library.replacingEvent(at: location, with: EventProposal(draft: draft, status: .dismissed))
        #expect(updated.event(at: location)?.status == .dismissed)
    }

    @Test func findsNoEventAtUnknownLocation() {
        let (library, chatID, messageID) = library(.digest([item("1", nil)], totalCount: 1))
        #expect(library.event(at: EventLocation(chatID: chatID, messageID: messageID, mailID: "1")) == nil)
        #expect(library.event(at: EventLocation(chatID: chatID, messageID: messageID)) == nil)
        #expect(library.event(at: EventLocation(chatID: UUID(), messageID: messageID, mailID: "1")) == nil)
    }

    @Test func remembersHandledEventsWhenMailIsDigestedAgain() {
        let (library, _, _) = library(.digest([item("1", .saved), item("2", .dismissed), item("3", .pending)], totalCount: 3))
        let again = library.carryingOverHandledEvents(to: ["1", "2", "3", "4"].map { item($0, .pending) })
        #expect(again.map { $0.event?.status } == [.saved, .dismissed, .pending, .pending])
    }

    @Test func keepsMailEventsOutOfLaterPrompts() {
        let history = [ChatMessage(role: .assistant, content: .digest([item("1", .saved)], totalCount: 1))]
        #expect(!Prompts.request("고마워", history: history, now: Fixture.date(2027, 1, 2), calendar: Fixture.calendar).contains("면접"))
    }

    @Test func readsDigestsSavedBeforeEventsExisted() throws {
        let json = #"{"id":"1","sender":"a","subject":"b","receivedAt":0,"status":"high","summary":"c"}"#
        #expect(try JSONDecoder().decode(MailDigestItem.self, from: Data(json.utf8)).event == nil)
    }
}
