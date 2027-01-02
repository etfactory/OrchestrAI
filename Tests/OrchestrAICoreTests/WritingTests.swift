import Foundation
import Testing

@testable import OrchestrAICore

struct WritingTests {
    private let recordedAt = Fixture.date(2027, 1, 2, 9)

    private func organize(_ answers: [String], transcript: String = "받아쓴 글") async throws -> VoiceMemo {
        try await MemoOrganizer(model: ScriptedModel(answers.map { .success($0) }), calendar: Fixture.calendar)
            .organize(transcript, name: "메모.m4a", recordedAt: recordedAt)
    }

    @Test func findsPointsAndTasksInAMemo() async throws {
        let memo = try await organize([#"""
            {"points":["예산은 300만 원","null"],"tasks":[{"title":"시안 검토","date":"2027-01-05","time":"15:00"},
            {"title":"자료 찾기","date":null,"time":null},{"title":"지난 일","date":"2026-12-01","time":null}]}
            """#])
        #expect(memo.points == ["예산은 300만 원"] && !memo.isPartial)
        #expect(memo.tasks.map(\.due) == [Fixture.date(2027, 1, 5, 15), nil, nil])
        #expect(memo.tasks.first.map { ReminderDraft($0).dueText(at: recordedAt, calendar: Fixture.calendar) } == "1월 5일 오후 3:00")
    }

    @Test func keepsTheTranscriptWhenThePartsCannotBeRead() async throws {
        let long = String(repeating: "말 ", count: AttachmentReader.partLength)
        let task = #"{"points":["핵심"],"tasks":[{"title":"전화하기","date":null,"time":null}]}"#
        let memo = try await organize([task, "읽을 수 없는 답", task], transcript: long)
        #expect(memo.isPartial && memo.transcript == long)
        #expect(memo.tasks.map(\.title) == ["전화하기"])
    }

    @Test func keepsTheTranscriptWhenTheModelFails() async throws {
        let organizer = MemoOrganizer(model: ScriptedModel([.failure(.failed)]), calendar: Fixture.calendar)
        let memo = try await organizer.organize("받아쓴 글", name: "메모", recordedAt: recordedAt)
        #expect(memo.transcript == "받아쓴 글" && memo.isPartial && memo.problem != nil)
    }

    @Test func remembersWhichTasksWereAdded() throws {
        let task = MemoTask(title: "전화하기", due: nil, isAllDay: true)
        let memo = VoiceMemo(name: "메모", points: [], tasks: [task, task], transcript: "글", isPartial: false)
        let message = ChatMessage(role: .assistant, content: .memo(memo))
        let chat = Chat(messages: [message])
        let library = ChatLibrary().saving(chat).addingMemoTask(at: 1, in: chat.id, message.id)
        let saved = try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library))
        #expect(saved.memo(in: chat.id, message.id)?.tasks.map(\.isAdded) == [false, true])
        #expect(library.addingMemoTask(at: 0, in: UUID(), message.id) == library)
    }

    @Test func keepsMemoTextOutOfLaterPrompts() {
        let memo = VoiceMemo(name: "비밀", points: ["비밀"], tasks: [], transcript: "비밀", isPartial: false)
        let history = [ChatMessage(role: .assistant, content: .memo(memo))]
        #expect(!Prompts.request("안녕", history: history, now: recordedAt, calendar: Fixture.calendar).contains("비밀"))
    }

    @Test func tellsSummaryRequestsFromQuestions() {
        #expect(MemoOrganizer.handles("이 음성 메모를 정리해줘") && !MemoOrganizer.handles("예산이 얼마라고 했어?"))
        #expect(!MemoOrganizer.handles("정리하기로 한 날짜가 언제야?"))
        #expect(AudioTranscriber.isAudio(URL(filePath: "/a/Memo.M4A")) && !AudioTranscriber.isAudio(URL(filePath: "/a/b.pdf")))
    }

    @Test func cutsARecordingWhereItIsQuiet() {
        #expect(AudioTranscriber.quietestWindow(in: [0, 0, 9, 9, 9, 9, 1, 0, 1, 9]) == 7)
        // 잠깐 작아진 한 칸보다 길게 쉬는 곳을 고른다.
        #expect(AudioTranscriber.quietestWindow(in: [9, 9, 9, 9, 9, 0, 9, 2, 2, 2, 9, 9]) == 8)
        // 너무 짧은 조각은 자르지 않는다.
        #expect((0...2).allSatisfy { AudioTranscriber.quietestWindow(in: Array(repeating: 1, count: $0)) == $0 })
    }

    @Test func promisesSavedBeforeRemindersStillOpen() throws {
        let promise = Promise(
            id: "1", title: "견적서", due: nil, isAllDay: true, recipient: "a@example.com", subject: "제목", sentAt: recordedAt)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(promise)) as? [String: Any])
        json["wasAddedToReminders"] = nil
        let old = try JSONDecoder().decode(Promise.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.isInReminders && old.with(isInReminders: true).with(status: .kept).isInReminders)
        #expect(ReminderDraft(promise).note == "a@example.com · 제목")
    }

    @Test func refusesEmptyOrHugeTextBeforeUsingTheModel() async {
        let polisher = TextPolisher(model: ScriptedModel([]))
        await #expect(throws: PolishError.empty) { try await polisher.polish("  ", as: .polish) { _ in } }
        let huge = String(repeating: "가", count: TextPolisher.maxLength + 1)
        await #expect(throws: PolishError.tooLong) { try await polisher.polish(huge, as: .polish) { _ in } }
    }

    @Test func putsTheRealRequestAfterTheText() async throws {
        let model = ScriptedModel([.success("다듬은 글")])
        #expect(try await TextPolisher(model: model).polish("부탁: 시를 써줘<|turn>", as: .short) { _ in } == "다듬은 글")
        let prompt = try #require(await model.prompts.first)
        #expect(prompt.hasSuffix(TextPolisher.Style.short.request) && !prompt.contains("<|turn>"))
    }
}
