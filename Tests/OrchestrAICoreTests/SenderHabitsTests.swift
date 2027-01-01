import Foundation
import Testing
@testable import OrchestrAICore

struct SenderHabitsTests {
    private let now = Fixture.date(2027, 1, 2, 9)
    private let calendar = Fixture.calendar

    private func item(_ id: String, from sender: String = "김 <kim@example.com>") -> MailDigestItem {
        Fixture.digestItem(id, sender: sender)
    }

    private func library(handled: Int = 0, ignored: Int = 0) -> ChatLibrary {
        let decisions = Array(repeating: true, count: handled) + Array(repeating: false, count: ignored)
        return decisions.enumerated().reduce(ChatLibrary()) { library, decision in
            library.learning(from: item("\(decision.offset)"), isHandled: decision.element, now: now)
        }
    }

    @Test(arguments: [
        (0, 0, nil), (1, 0, nil), (2, 0, SenderStanding.preferred), (0, 1, nil), (0, 2, .ignored),
        (2, 2, nil), (3, 2, .preferred), (2, 3, .ignored),
    ])
    func needsTwoDecisionsAndAMajority(handled: Int, ignored: Int, expected: SenderStanding?) {
        #expect(library(handled: handled, ignored: ignored).standing(of: "kim@example.com", at: now) == expected)
    }

    @Test func oneMailCountsOnceAndTheLastDecisionWins() {
        let mail = item("1")
        let twice = ChatLibrary().learning(from: mail, isHandled: true, now: now).learning(from: mail, isHandled: true, now: now)
        #expect(twice.standing(of: mail.sender, at: now) == nil)
        let changed = library(ignored: 2).learning(from: item("1"), isHandled: true, now: now)
        #expect(changed.standing(of: mail.sender, at: now) == nil)
    }

    @Test func recognizesTheAddressWhateverTheName() {
        let library = library(handled: 2)
        #expect(library.standing(of: "김 대리 <KIM@Example.com>", at: now) == .preferred)
        #expect(library.standing(of: "\"kim@example.com\" <other@example.com>", at: now) == nil)
    }

    @Test func forgetsASenderOnRequestAndOldDecisionsByItself() {
        #expect(library(ignored: 3).forgettingSender("kim@example.com").standing(of: "kim@example.com", at: now) == nil)
        #expect(library(ignored: 2).standing(of: "kim@example.com", at: now + 179 * 86_400) == .ignored)
        #expect(library(ignored: 2).standing(of: "kim@example.com", at: now + 181 * 86_400) == nil)
    }

    @Test func anotherMailWithAReusedNumberIsANewDecision() {
        let reused = Fixture.digestItem("0", receivedAt: now, sender: "kim@example.com")
        let library = library(ignored: 1)
        #expect(!library.isIgnored(reused))
        #expect(library.learning(from: reused, isHandled: false, now: now).standing(of: reused.sender, at: now) == .ignored)
    }

    @Test func learnsNothingAboutAnUnreadableSender() {
        let library = ["1", "2"].reduce(ChatLibrary()) { $0.learning(from: item($1, from: " "), isHandled: false, now: now) }
        #expect(library.standing(of: "", at: now) == nil)
        #expect(library.isIgnored(item("1", from: " ")))
    }

    @Test func ignoringLeavesAnEventThatIsAlreadyOver() {
        let draft = EventDraft(title: "회의", start: now - 7_200, end: now - 3_600, isAllDay: false, location: nil)
        let over = Fixture.digestItem("1", event: EventProposal(draft: draft, status: .pending))
        let open = Fixture.digestItem("2", event: EventProposal(draft: draft.with(start: now), status: .pending))
        let library = ChatLibrary().receiving([over, open], now: now)
            .ignoringMail(over, now: now, calendar: calendar).ignoringMail(open, now: now, calendar: calendar)
        #expect(library.inbox.map(\.mail.event?.status) == [.pending, .dismissed])
        #expect(library.inbox.map(\.isDone) == [true, true])
    }

    @Test func sortsWaitingMailBySenderWithoutDroppingAny() {
        let learned = library(handled: 2)
            .learning(from: item("8", from: "ad@example.com"), isHandled: false, now: now)
            .learning(from: item("9", from: "ad@example.com"), isHandled: false, now: now)
        let library = learned.receiving([
            item("a", from: "ad@example.com"), item("b", from: "new@example.com"), item("c"), item("d", from: "new@example.com"),
        ], now: now)
        #expect(library.waitingMail(at: now, calendar: calendar).map(\.id) == ["c", "b", "d", "a"])
        #expect(library.urgentMail(at: now, calendar: calendar).map(\.id) == ["c", "b", "d"])
    }

    @Test func survivesSavingAndOpensOlderFiles() throws {
        let library = library(handled: 2)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        let old = try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8))
        #expect(old.senderDecisions.isEmpty)
    }
}
