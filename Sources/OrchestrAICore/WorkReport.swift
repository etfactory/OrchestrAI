import Foundation

/// 리포트가 다루는 기간.
public enum WorkPeriod: String, CaseIterable, Codable, Sendable {
    case today, yesterday, thisWeek, lastWeek

    public var title: String {
        switch self {
        case .today: "오늘"
        case .yesterday: "어제"
        case .thisWeek: "이번 주"
        case .lastWeek: "지난주"
        }
    }

    /// 한 주는 월요일에 시작한다.
    public func interval(at now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let sinceMonday = (calendar.component(.weekday, from: now) + 5) % 7
        return switch self {
        case .today: DateInterval(start: today, end: day(1))
        case .yesterday: DateInterval(start: day(-1), end: today)
        case .thisWeek: DateInterval(start: day(-sinceMonday), end: day(1))
        case .lastWeek: DateInterval(start: day(-sinceMonday - 7), end: day(-sinceMonday))
        }
    }

    /// 아침에 저절로 만들 리포트. 월요일에는 지난주를 돌아본다.
    public static func automatic(at now: Date, calendar: Calendar) -> WorkPeriod {
        calendar.component(.weekday, from: now) == 2 ? .lastWeek : .yesterday
    }
}

public struct Commit: Codable, Equatable, Sendable {
    public let date: Date
    public let subject: String
    public let files: Int
    public let added: Int
    public let removed: Int

    public init(date: Date, subject: String, files: Int, added: Int, removed: Int) {
        self.date = date
        self.subject = subject
        self.files = files
        self.added = added
        self.removed = removed
    }
}

/// 한 저장소에서 한 일.
public struct RepositoryWork: Codable, Equatable, Sendable {
    public let name: String
    public let commits: [Commit]
    /// 커밋 제목을 묶어 설명한 글. 설명하지 못했으면 nil.
    public let summary: String?

    public init(name: String, commits: [Commit], summary: String? = nil) {
        self.name = name
        self.commits = commits
        self.summary = summary
    }

    public var countText: String {
        let added = commits.reduce(0) { $0 + $1.added }, removed = commits.reduce(0) { $0 + $1.removed }
        return "커밋 \(commits.count)개 · 추가 \(added)줄 · 삭제 \(removed)줄"
    }

    func summarized(_ summary: String) -> RepositoryWork { RepositoryWork(name: name, commits: commits, summary: summary) }
}

public struct WorkReport: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let period: WorkPeriod
    public let interval: DateInterval
    public let repositories: [RepositoryWork]
    /// 읽지 못한 저장소.
    public let problems: [String]

    public init(period: WorkPeriod, interval: DateInterval, repositories: [RepositoryWork], problems: [String]) {
        id = UUID()
        self.period = period
        self.interval = interval
        self.repositories = repositories
        self.problems = problems
    }

    /// "어제"는 다음 날이면 틀린 말이 되므로 날짜로 적는다.
    public func title(calendar: Calendar) -> String {
        func day(_ date: Date) -> String { date.korean(.dateTime.month().day().weekday(), calendar: calendar) }
        let last = interval.end - 1
        return calendar.isDate(interval.start, inSameDayAs: last) ? day(interval.start) : "\(day(interval.start)) ~ \(day(last))"
    }

    /// 다른 곳에 붙여 넣을 글.
    public func text(calendar: Calendar) -> String {
        let parts = repositories.map { work in
            "[\(work.name)] \(work.countText)\n" + (work.summary ?? work.commits.map { "- \($0.subject)" }.joined(separator: "\n"))
        }
        return (["작업 리포트: \(title(calendar: calendar))"] + parts + problems).joined(separator: "\n\n")
    }
}

/// 커밋 제목을 읽기 쉬운 글로 묶는다. 숫자는 모델에 맡기지 않는다.
public struct WorkReporter: Sendable {
    static let maxSubjects = 80
    private static let maxTokens = 500
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    public func summarize(_ work: RepositoryWork) async throws -> RepositoryWork {
        let text = try await model.respond(
            instructions: Prompts.workSummary, prompt: Prompts.workRequest(work), maxTokens: Self.maxTokens)
        try Task.checkCancellation()
        guard let text = text.nonBlank else { throw AgentError.unreadableResponse }
        let left = work.commits.count - Self.maxSubjects
        return work.summarized(left > 0 ? "\(text)\n(최근 커밋 \(Self.maxSubjects)개만 보고 쓴 설명입니다.)" : text)
    }
}

extension ChatLibrary {
    private static let maxReports = 30

    /// 같은 기간을 다시 만들면 예전 것을 대신한다. 다만 일부를 읽지 못한 리포트가 온전한 것을 밀어내지는 않는다.
    public func adding(_ report: WorkReport) -> ChatLibrary {
        if !report.problems.isEmpty, reports.contains(where: { $0.interval == report.interval && $0.problems.isEmpty }) { return self }
        return with(reports: Array(([report] + reports.filter { $0.interval != report.interval }).prefix(Self.maxReports)))
    }

    public func removingReport(_ id: UUID) -> ChatLibrary { with(reports: reports.filter { $0.id != id }) }
}
