import Foundation
import Testing
@testable import OrchestrAICore

struct InboxTests {
    private let now = Fixture.date(2027, 1, 2, 9)
    private let draft = EventDraft(
        title: "면접", start: Fixture.date(2027, 1, 6, 14), end: Fixture.date(2027, 1, 6, 15), isAllDay: false, location: nil)

    private func item(
        _ id: String, _ status: MailDigestItem.Status = .high, event: EventStatus? = nil, summary: String = "요약",
        version: Int? = MailDigester.version, receivedAt: Date = Fixture.date(2027, 1, 2)
    ) -> MailDigestItem {
        MailDigestItem(
            id: id, sender: "a@example.com", subject: "제목", receivedAt: receivedAt, status: status, summary: summary,
            action: nil, event: event.map { EventProposal(draft: draft, status: $0) }, version: version)
    }

    private func waiting(_ library: ChatLibrary, at date: Date? = nil) -> [String] {
        library.inbox.filter { $0.needsDecision(at: date ?? now, calendar: Fixture.calendar) }.map(\.id)
    }

    @Test func asksOnlyAboutMailThatNeedsADecision() {
        let library = ChatLibrary().receiving(
            [item("important"), item("ad", .low), item("note", .normal), item("invite", .normal, event: .pending), item("broken", .failed)],
            now: now)
        #expect(library.inbox.count == 5)
        #expect(waiting(library) == ["important", "invite", "broken"])
    }

    @Test func decisionsEmptyTheInbox() {
        let library = ChatLibrary().receiving([item("1"), item("2", event: .pending), item("3", event: .pending)], now: now)
            .finishingMail("1")
            .replacingEvent(at: EventLocation(inboxMailID: "2"), with: EventProposal(draft: draft, status: .saved))
            .replacingEvent(at: EventLocation(inboxMailID: "3"), with: EventProposal(draft: draft, status: .dismissed))
        #expect(waiting(library).isEmpty)
        #expect(library.event(at: EventLocation(inboxMailID: "2"))?.status == .saved)
    }

    @Test func stopsAskingAboutAnEventThatIsOver() {
        let library = ChatLibrary().receiving([item("1", .normal, event: .pending)], now: now)
        #expect(waiting(library, at: Fixture.date(2027, 1, 7)).isEmpty)
    }

    @Test func receivingTheSameMailAgainKeepsEditsAndDecisions() {
        let edited = EventProposal(draft: draft.with(title: "고친 제목"), status: .pending)
        let library = ChatLibrary().receiving([item("1", event: .pending), item("2")], now: now)
            .replacingEvent(at: EventLocation(inboxMailID: "1"), with: edited)
            .finishingMail("2")
            .receiving([item("1", event: .pending), item("2"), item("3")], now: now)
        #expect(library.inbox.map(\.id) == ["1", "2", "3"])
        #expect(library.event(at: EventLocation(inboxMailID: "1")) == edited)
        #expect(waiting(library) == ["1", "3"])
    }

    @Test func aBetterSummaryReplacesAFailedOneInPlace() {
        let library = ChatLibrary().receiving([item("1", .failed), item("2")], now: now)
            .receiving([item("1", summary: "새 요약")], now: now)
        #expect(library.inbox.map(\.mail.summary) == ["새 요약", "요약"])
    }

    @Test func retriesUnreadableMailOnlyAFewTimes() {
        let mail = Fixture.mail(id: "1")
        var library = ChatLibrary()
        #expect(library.needsSummary(mail))
        for _ in 0..<InboxItem.maxAttempts {
            #expect(library.needsSummary(mail))
            library = library.receiving([item("1", .failed)], now: now)
        }
        #expect(!library.needsSummary(mail))
        #expect(!ChatLibrary().receiving([item("1")], now: now).needsSummary(mail))
        #expect(!ChatLibrary().receiving([item("1", .failed)], now: now).finishingMail("1").needsSummary(mail))
    }

    @Test func forgetsOldMailButNeverAnOpenDecision() {
        let old = Fixture.date(2026, 12, 20)
        let library = ChatLibrary().receiving([item("open", receivedAt: old), item("ad", .low, receivedAt: old)], now: old)
            .receiving([item("new", .low)], now: now)
        #expect(library.inbox.map(\.id) == ["open", "new"])
    }

    @Test func keepsAnUpcomingEventFromOldMail() {
        let received = Fixture.date(2026, 12, 20)
        let library = ChatLibrary().receiving([item("1", .normal, event: .pending, receivedAt: received)], now: received)
        #expect(library.receiving([], now: now).inbox.map(\.id) == ["1"])
        #expect(library.receiving([], now: Fixture.date(2027, 1, 20)).inbox.isEmpty)
    }

    @Test func chatAndInboxShareEdits() {
        let message = ChatMessage(role: .assistant, content: .digest([item("1", event: .pending)], totalCount: 1))
        let chat = Chat().appending(message)
        let inChat = EventLocation(chatID: chat.id, messageID: message.id, mailID: "1")
        let edited = EventProposal(draft: draft.with(title: "고친 제목"), status: .pending)
        let library = ChatLibrary().saving(chat).receiving([item("1", event: .pending)], now: now)
        #expect(library.replacingEvent(at: inChat, with: edited).event(at: EventLocation(inboxMailID: "1")) == edited)
        #expect(library.replacingEvent(at: EventLocation(inboxMailID: "1"), with: edited).event(at: inChat) == edited)
    }

    @Test func anotherTryNeverReplacesAnEditedEventOrAGoodSummary() {
        let edited = EventProposal(draft: draft.with(title: "고친 제목"), status: .pending)
        let unread = ChatLibrary().receiving([item("1", event: .pending, version: nil), item("2", version: nil)], now: now)
            .replacingEvent(at: EventLocation(inboxMailID: "1"), with: edited)
        let library = unread.receiving([item("1", event: .pending), item("2", .failed, summary: "실패")], now: now)
        #expect(library.event(at: EventLocation(inboxMailID: "1")) == edited)
        #expect(library.inbox[1].mail.summary == "요약")
        #expect(library.carryingOverEvents(to: [item("1", event: .pending)])[0].event == edited)
        #expect(library.carryingOverEvents(to: [item("1")])[0].event == nil)
    }

    @Test func chatAndInboxShareDecisionsInBothDirections() {
        let message = ChatMessage(role: .assistant, content: .digest([item("1", event: .pending), item("2", event: .pending)], totalCount: 2))
        let chat = Chat().appending(message)
        let inChat = { EventLocation(chatID: chat.id, messageID: message.id, mailID: $0) }
        let saved = EventProposal(draft: draft, status: .saved)
        let library = ChatLibrary().saving(chat).receiving([item("1", event: .pending), item("2", event: .pending)], now: now)
            .replacingEvent(at: inChat("1"), with: saved)
            .replacingEvent(at: EventLocation(inboxMailID: "2"), with: saved)
        #expect(library.event(at: EventLocation(inboxMailID: "1")) == saved)
        #expect(library.event(at: inChat("2")) == saved)
    }

    @Test func remembersSavedEventsAfterTheChatIsDeleted() {
        let chat = Chat()
        let library = ChatLibrary().saving(chat).receiving([item("1", event: .saved)], now: now).removingChat(chat.id)
        #expect(library.carryingOverEvents(to: [item("1", event: .pending)])[0].event?.status == .saved)
    }

    @Test func settlesOtherCopiesEvenWhenTheChatIsGone() {
        let mail = item("1", event: .pending)
        let library = ChatLibrary().receiving([mail], now: now)
            .settlingEvents(of: mail, with: EventProposal(draft: draft, status: .saved))
        #expect(library.event(at: EventLocation(inboxMailID: "1"))?.status == .saved)
    }

    @Test func chatChangesKeepTheInbox() {
        let project = Project(name: "공장")
        let chat = Chat()
        let library = ChatLibrary().receiving([item("1")], now: now).adding(project).saving(chat)
            .renamingProject(project.id, to: "새").movingChat(chat.id, to: project.id).renamingChat(chat.id, to: "이름")
            .removingProject(project.id).removingChat(chat.id)
        #expect(library.inbox.map(\.id) == ["1"])
    }

    @Test func savesInboxAndReadsLibrariesFromBeforeItExisted() throws {
        let library = ChatLibrary().receiving([item("1", event: .pending)], now: now)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8)) == ChatLibrary())
    }
}

struct AutomationRuleTests {
    private func allows(
        onPower: Bool = true, idle: TimeInterval = 600, mail: Bool = true, strained: Bool = false
    ) -> Bool {
        AutomationRule.allowsWork(
            MacConditions(isOnPower: onPower, idleSeconds: idle, isMailOpen: mail, isStrained: strained))
    }

    @Test func worksOnlyWhenItDisturbsNobody() {
        #expect(allows())
        #expect(!allows(onPower: false))
        #expect(!allows(idle: 30))
        #expect(!allows(mail: false))
        #expect(!allows(strained: true))
    }

    @Test func checksAgainOnlyAfterTheInterval() {
        let now = Fixture.date(2027, 1, 2, 9)
        #expect(AutomationRule.isDue(lastCheck: nil, now: now))
        #expect(!AutomationRule.isDue(lastCheck: now - 60, now: now))
        #expect(AutomationRule.isDue(lastCheck: now - AutomationRule.interval, now: now))
    }
}
