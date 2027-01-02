import Foundation

/// 바뀌는지 지켜보는 웹페이지 하나.
public struct PageWatch: Codable, Equatable, Identifiable, Sendable {
    /// 사용자에게 알린 변화.
    public struct Alert: Codable, Equatable, Sendable {
        /// 아직 확인하지 않은 변화들. 마지막 것이 가장 새롭다.
        public let summaries: [String]
        public let date: Date
        public let isSeen: Bool
    }

    private struct JudgeFailure: Codable, Equatable {
        let reason: String
        let date: Date
    }

    /// 확인하는 간격으로 고를 수 있는 분.
    public static let intervals = [10, 30, 60, 180, 1_440]
    public static let defaultInterval = 60
    private static let maxNameLength = 40
    static let maxConditionLength = 200
    private static let maxRetryInterval: TimeInterval = 30 * 60
    private static let maxLineLength = 200
    private static let maxUnseen = 3

    public let id: UUID
    public let name: String
    /// 도우미에게 넘기는 설명서. 플러그인과 똑같이 주소를 확인한다.
    public let manifest: PluginManifest
    /// 기다리는 것. 비어 있으면 의미 있는 변화는 모두 알린다.
    public let condition: String
    public private(set) var interval: Int
    public private(set) var isOn = true
    /// 마지막으로 판단을 마친 내용. 처음 읽기 전에는 nil.
    private(set) var baseline: [String]?
    /// 읽었지만 아직 판단하지 않은 내용.
    private(set) var latest: [String]?
    public private(set) var checkedAt: Date?
    private var readProblem: String?
    private var judgeFailure: JudgeFailure?
    /// 내용 대신 나온 오류나 접속 확인 화면.
    private var blocked: [String]?
    private var triedAt: Date?
    public private(set) var alert: Alert?

    public init(address: String, name: String, condition: String, interval: Int) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address.contains("://") ? address : "https://" + address) else { throw PluginError.badAddress }
        manifest = try PluginManifest(watching: url)
        id = UUID()
        self.name = name.singleLine(maxLength: Self.maxNameLength).nonBlank ?? manifest.host
        self.condition = condition.singleLine(maxLength: Self.maxConditionLength)
        self.interval = interval
    }

    /// 판단을 기다리는 변화.
    public var change: PageChange? {
        guard let baseline, let latest else { return nil }
        return PageChange(from: baseline, to: latest)
    }

    public var hasChange: Bool { latest != nil }

    public var problem: String? {
        readProblem ?? judgeFailure.map { "바뀐 내용을 판단하지 못했습니다. 잠시 뒤 다시 시도합니다. \($0.reason)" }
            ?? blocked.map { _ in "사이트가 내용 대신 오류나 접속 확인 화면을 보여 주었습니다." }
    }

    /// 판단에 실패하면 잠시 쉰다. 매분 다시 시도하면 다른 일이 모델을 쓰지 못한다.
    func needsJudging(at now: Date) -> Bool {
        isOn && hasChange && (judgeFailure.map { now.timeIntervalSince($0.date) >= Self.maxRetryInterval } ?? true)
    }

    public var unseenAlert: Alert? { alert.flatMap { $0.isSeen ? nil : $0 } }

    func isDue(at now: Date) -> Bool {
        guard isOn else { return false }
        guard let triedAt else { return true }
        let interval = TimeInterval(interval) * 60
        return now.timeIntervalSince(triedAt) >= (readProblem == nil ? interval : min(interval, Self.maxRetryInterval))
    }

    private func with(_ change: (inout PageWatch) -> Void) -> PageWatch {
        var copy = self
        change(&copy)
        return copy
    }

    func changing(interval: Int? = nil, isOn: Bool? = nil) -> PageWatch {
        with {
            $0.interval = interval ?? $0.interval
            $0.isOn = isOn ?? $0.isOn
        }
    }

    /// 기준과 다른 새 내용인지. 아직 덜 불러온 화면일 수 있어, 맞으면 한 번 더 읽고 적는다.
    public func isNews(_ text: String) -> Bool {
        let lines = Self.lines(of: text)
        guard let baseline, lines != latest, lines != blocked else { return false }
        return PageChange(from: baseline, to: lines) != nil
    }

    func recording(_ result: Result<String, InstalledPlugin.Failure>, now: Date) -> PageWatch {
        with { watch in
            watch.triedAt = now
            switch result {
            case .failure(let failure): watch.readProblem = failure.reason
            case .success(let text):
                let lines = Self.lines(of: text)
                watch.readProblem = nil
                watch.checkedAt = now
                watch.latest = nil
                // 이미 막힌 것으로 판단한 화면이 그대로면 다시 판단하지 않는다.
                if lines == watch.blocked { return }
                guard let baseline = watch.baseline else { return watch.baseline = lines }
                if PageChange(from: baseline, to: lines) == nil {
                    watch.blocked = nil
                    watch.judgeFailure = nil
                } else {
                    watch.latest = lines
                }
            }
        }
    }

    /// `change`를 판단한 결과를 적는다. 판단하는 동안 새로 읽은 내용은 다음 차례에 본다.
    func settling(_ change: PageChange, as verdict: PageVerdict, now: Date) -> PageWatch {
        with { watch in
            guard watch.baseline == change.old else { return }
            if watch.latest == change.new { watch.latest = nil }
            watch.judgeFailure = nil
            // 막힌 화면을 기준으로 삼으면 원래 화면이 돌아왔을 때 바뀐 것으로 보인다.
            guard verdict != .blocked else { return watch.blocked = change.new }
            watch.blocked = nil
            watch.baseline = change.new
            guard case .match(let summary) = verdict else { return }
            // 아직 보지 않은 변화가 새 변화에 가려지지 않게 한다.
            let unseen = watch.unseenAlert?.summaries ?? []
            watch.alert = Alert(summaries: (unseen + [summary]).suffix(Self.maxUnseen), date: now, isSeen: false)
        }
    }

    func failingToJudge(_ reason: String, now: Date) -> PageWatch {
        with { $0.judgeFailure = JudgeFailure(reason: reason, date: now) }
    }

    func seeingAlert() -> PageWatch {
        with { $0.alert = $0.alert.map { Alert(summaries: $0.summaries, date: $0.date, isSeen: true) } }
    }

    private static func lines(of text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).flatMap { line in
            // 긴 줄은 버리지 않고 나눈다. 뒷부분이 바뀐 것을 놓치지 않기 위해서다.
            var rest = Substring(String(line).singleLine(maxLength: line.count))
            var pieces: [String] = []
            while !rest.isEmpty {
                pieces.append(String(rest.prefix(maxLineLength)))
                rest = rest.dropFirst(maxLineLength)
            }
            return pieces.compactMap(\.nonBlank)
        }
    }
}

/// 두 번 읽은 글의 차이. 순서만 바뀐 줄은 변화로 치지 않는다.
/// "품절"처럼 되풀이되는 줄은 어느 것이 바뀌었는지 알 수 있게 앞의 이름과 묶어 "270 > 품절"로 비교한다.
public struct PageChange: Equatable, Sendable {
    let old: [String]
    let new: [String]
    public let added: [String]
    public let removed: [String]

    init?(from old: [String], to new: [String]) {
        let repeated = Self.repeatedLines(in: old).union(Self.repeatedLines(in: new))
        let (oldLines, newLines) = (Self.named(old, repeated: repeated), Self.named(new, repeated: repeated))
        added = Self.extra(in: newLines, comparedTo: oldLines)
        removed = Self.extra(in: oldLines, comparedTo: newLines)
        guard !added.isEmpty || !removed.isEmpty else { return nil }
        self.old = old
        self.new = new
    }

    private static func counts(_ lines: [String]) -> [String: Int] { Dictionary(lines.map { ($0, 1) }, uniquingKeysWith: +) }
    private static func repeatedLines(in lines: [String]) -> Set<String> { Set(counts(lines).filter { $0.value > 1 }.keys) }

    private static func named(_ lines: [String], repeated: Set<String>) -> [String] {
        var name: String?
        return lines.map { line in
            guard repeated.contains(line) else {
                name = line
                return line
            }
            return name.map { "\($0) > \(line)" } ?? line
        }
    }

    /// `others`에 있는 수만큼 빼고 남는 줄.
    private static func extra(in lines: [String], comparedTo others: [String]) -> [String] {
        var left = counts(others)
        return lines.filter { line in
            guard let count = left[line], count > 0 else { return true }
            left[line] = count - 1
            return false
        }
    }

    /// 모델이 한 번에 볼 수 있는 크기로 나눈 사라진 줄과 새 줄.
    func parts(maxLength: Int) -> [(removed: [String], added: [String])] {
        let (removed, added) = (Self.groups(removed, maxLength: maxLength), Self.groups(added, maxLength: maxLength))
        return (0..<max(removed.count, added.count)).map {
            (removed.indices.contains($0) ? removed[$0] : [], added.indices.contains($0) ? added[$0] : [])
        }
    }

    private static func groups(_ lines: [String], maxLength: Int) -> [[String]] {
        var length = 0
        return lines.reduce(into: []) { groups, line in
            length += line.count
            if groups.isEmpty || length > maxLength {
                groups.append([line])
                length = line.count
            } else {
                groups[groups.count - 1].append(line)
            }
        }
    }
}

public enum PageVerdict: Equatable, Sendable {
    case match(String)
    /// 기다리던 것이 아니거나 사소한 변화.
    case other
    case blocked
}

/// 바뀐 부분이 사용자가 기다리던 것인지 판단한다. 페이지의 글은 알림에만 쓰고 이후 대화에 넣지 않는다.
public struct PageJudge: Sendable {
    private struct Payload: Decodable {
        let result: String
        let summary: String?
    }

    private static let maxTokens = 300
    private static let maxSummaryLength = 160
    private static let maxPartLength = 1_500
    private static let maxParts = 6
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    /// 많이 바뀌었으면 나누어 보고, 기다리던 것이 나오면 멈춘다.
    public func judge(_ change: PageChange, for watch: PageWatch) async throws -> PageVerdict {
        let parts = change.parts(maxLength: Self.maxPartLength)
        for part in parts.prefix(Self.maxParts) {
            let verdict = try await judge(removed: part.removed, added: part.added, for: watch)
            if verdict != .other { return verdict }
        }
        return parts.count > Self.maxParts ? .match("한꺼번에 많이 바뀌어 다 살펴보지 못했습니다. 페이지를 확인해 주세요.") : .other
    }

    private func judge(removed: [String], added: [String], for watch: PageWatch) async throws -> PageVerdict {
        let output = try await model.respond(
            instructions: Prompts.pageChange, prompt: Prompts.pageChangeRequest(removed: removed, added: added, for: watch), maxTokens: Self.maxTokens)
        try Task.checkCancellation()
        let fallback = (added.first ?? removed.first ?? "").singleLine(maxLength: Self.maxSummaryLength)
        // 놓치는 것보다 한 번 더 알리는 편이 낫다.
        guard let payload = try? JSONExtractor.decode(Payload.self, from: output) else {
            return .match("내용이 바뀌었지만 무엇인지 판단하지 못했습니다: \(fallback)")
        }
        switch payload.result {
        case "other": return .other
        case "blocked": return .blocked
        default: return .match(payload.summary?.modelValue?.singleLine(maxLength: Self.maxSummaryLength) ?? fallback)
        }
    }
}

extension ChatLibrary {
    public static let maxWatches = 20

    public func adding(_ watch: PageWatch) -> ChatLibrary { with(watches: watches + [watch]) }
    public func removingWatch(_ id: UUID) -> ChatLibrary { with(watches: watches.filter { $0.id != id }) }

    public func changingWatch(_ id: UUID, interval: Int? = nil, isOn: Bool? = nil) -> ChatLibrary {
        updatingWatch(id) { $0.changing(interval: interval, isOn: isOn) }
    }

    public func recordingPage(_ result: Result<String, InstalledPlugin.Failure>, for id: UUID, now: Date) -> ChatLibrary {
        updatingWatch(id) { $0.recording(result, now: now) }
    }

    public func settling(_ change: PageChange, as verdict: PageVerdict, for id: UUID, now: Date) -> ChatLibrary {
        updatingWatch(id) { $0.settling(change, as: verdict, now: now) }
    }

    public func failingToJudge(_ id: UUID, reason: String, now: Date) -> ChatLibrary {
        updatingWatch(id) { $0.failingToJudge(reason, now: now) }
    }

    public func watchesToJudge(at now: Date) -> [PageWatch] { watches.filter { $0.needsJudging(at: now) } }

    public func seeingAlert(of id: UUID) -> ChatLibrary { updatingWatch(id) { $0.seeingAlert() } }

    public func dueWatches(at now: Date) -> [PageWatch] { watches.filter { $0.isDue(at: now) } }
    public var unseenWatches: [PageWatch] { watches.filter { $0.unseenAlert != nil } }

    private func updatingWatch(_ id: UUID, _ change: (PageWatch) -> PageWatch) -> ChatLibrary {
        with(watches: watches.map { $0.id == id ? change($0) : $0 })
    }
}

extension Announcement {
    /// 알릴 변화가 없으면 nil.
    public init?(watch: PageWatch) {
        guard let summary = watch.unseenAlert?.summaries.last else { return nil }
        self.init(title: "페이지 변경: \(watch.name)", body: summary)
    }
}
