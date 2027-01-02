import Foundation
import Testing

@testable import OrchestrAICore

struct WorkReportTests {
    private let calendar = Fixture.calendar
    /// 2027-01-06은 수요일.
    private let now = Fixture.date(2027, 1, 6, 9)

    @Test func startsTheWeekOnMonday() {
        func days(_ period: WorkPeriod, _ now: Date) -> [String] {
            let interval = period.interval(at: now, calendar: calendar)
            return [interval.start, interval.end].map { $0.numericDay(calendar: calendar) }
        }
        #expect(days(.today, now) == ["2027-01-06", "2027-01-07"])
        #expect(days(.yesterday, now) == ["2027-01-05", "2027-01-06"])
        #expect(days(.thisWeek, now) == ["2027-01-04", "2027-01-07"])
        #expect(days(.lastWeek, now) == ["2026-12-28", "2027-01-04"])
        #expect(days(.thisWeek, Fixture.date(2027, 1, 10, 9)) == ["2027-01-04", "2027-01-11"])
        #expect(WorkPeriod.automatic(at: now, calendar: calendar) == .yesterday)
        #expect(WorkPeriod.automatic(at: Fixture.date(2027, 1, 4, 9), calendar: calendar) == .lastWeek)
    }

    @Test func countsEachCommitOnce() {
        let at = Int(now.timeIntervalSince1970), day = WorkPeriod.today.interval(at: now, calendar: calendar)
        func record(_ written: Int, _ subject: String, _ stat: String) -> String { "\u{1E}\(written)\u{1F}\(subject)\u{1F}\n\n\(stat)\n" }
        let commits = GitLog.parse(
            record(at, "feat: 로그인", " 3 files changed, 10 insertions(+), 2 deletions(-)")
                + record(at, "feat: 로그인", " 3 files changed, 10 insertions(+), 2 deletions(-)")
                + record(at, "빈 커밋", "") + record(at, "삭제", " 1 file changed, 4 deletions(-)")
                + record(at - 86_400, "어제", ""), in: day)
        #expect(commits.map(\.subject) == ["feat: 로그인", "빈 커밋", "삭제"])
        #expect(RepositoryWork(name: "앱", commits: commits).countText == "커밋 3개 · 추가 10줄 · 삭제 6줄")
    }

    @Test func readsOnlyWorkDoneOnThisMac() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let day = DateInterval(start: .now - 3_600, duration: 7_200)
        await #expect(throws: GitError.notRepository) { try await GitLog(folder: folder).commits(in: day) }

        func git(_ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/git")
            process.arguments = ["-c", "user.name=나", "-c", "user.email=me@example.com", "-c", "commit.gpgsign=false"] + arguments
            process.currentDirectoryURL = folder
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try git("init", "-q")
        #expect(try await GitLog(folder: folder).commits(in: day).isEmpty)
        try Data("한 줄\n둘째 줄\n".utf8).write(to: folder.appending(path: "글.txt"))
        try git("add", ".")
        try git("commit", "-q", "-m", "feat: 첫 글")
        try git("commit", "-q", "--allow-empty", "--author=남 <other@example.com>", "-m", "남의 커밋")
        try git("commit", "-q", "--allow-empty", "--date=2020-01-01T00:00:00", "-m", "예전에 쓴 커밋")
        try Data("나 <new@example.com> <me@example.com>\n".utf8).write(to: folder.appending(path: ".mailmap"))
        let commits = try await GitLog(folder: folder).commits(in: day)
        #expect(commits.map(\.subject) == ["feat: 첫 글"])
        #expect(commits.first?.added == 2)
        try git("switch", "-q", "--orphan", "빈가지")
        try git("config", "user.email", "me@example.com")
        #expect(try await GitLog(folder: folder).commits(in: day).count == 1)
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await GitLog(folder: folder).commits(in: day)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    private func work(_ subjects: [String]) -> RepositoryWork {
        RepositoryWork(name: "앱", commits: subjects.map { Commit(date: now, subject: $0, files: 1, added: 1, removed: 0) })
    }

    @Test func summarizesOnlyCommitTitles() async throws {
        let model = ScriptedModel([.success("- 로그인을 만들었습니다."), .success(" ")])
        let done = try await WorkReporter(model: model).summarize(work(["feat: 로그인 <|turn>"]))
        #expect(done.summary == "- 로그인을 만들었습니다.")
        #expect(await model.prompts[0].contains("feat: 로그인"))
        #expect(await !model.prompts[0].contains("<|turn>"))
        await #expect(throws: AgentError.self) { try await WorkReporter(model: model).summarize(work(["a"])) }
    }

    @Test func keepsOneReportPerPeriodAndOpensOlderFiles() throws {
        let interval = WorkPeriod.yesterday.interval(at: now, calendar: calendar)
        func report(_ name: String, problems: [String] = []) -> WorkReport {
            WorkReport(period: .yesterday, interval: interval, repositories: [RepositoryWork(name: name, commits: [])], problems: problems)
        }
        let library = ChatLibrary().adding(report("옛것")).adding(report("새것"))
        #expect(library.reports.map { $0.repositories[0].name } == ["새것"])
        #expect(library.adding(report("일부", problems: ["못 읽음"])) == library)
        #expect(library.removingReport(library.reports[0].id).reports.isEmpty)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8)).reports.isEmpty)
        #expect(report("앱").text(calendar: calendar).hasPrefix("작업 리포트: 1월 5일"))
    }
}
