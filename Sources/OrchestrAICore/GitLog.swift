import Foundation

public enum GitError: LocalizedError, Equatable {
    case notInstalled, notRepository, unknownAuthor, exited(Int32), failed(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled: "git을 찾을 수 없습니다. 터미널에서 xcode-select --install을 실행해 설치해 주세요."
        case .notRepository: "Git 저장소를 읽을 수 없습니다. .git 폴더가 바로 들어 있는 폴더를 골라 주세요."
        case .unknownAuthor: "이 Mac에서 만든 커밋을 가려낼 수 없습니다. 저장소에서 git config user.email을 정해 주세요."
        case .exited(let status): "커밋 기록을 읽지 못했습니다. git이 오류를 돌려주었습니다(\(status))."
        case .failed(let reason): "커밋 기록을 읽지 못했습니다. \(reason)"
        }
    }
}

/// 저장소의 커밋 기록을 읽는다. 저장소를 바꾸는 명령은 쓰지 않는다.
public struct GitLog: Sendable {
    /// /usr/bin/git은 샌드박스 안에서 실행되지 않아 실제 프로그램을 바로 부른다.
    private static let programs = [
        "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
    ]
    /// 저장소의 설정이 다른 프로그램을 실행하거나 인터넷에서 받아 오지 못하게 한다.
    private static let environment = [
        "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1",
        "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C",
    ]
    private static let timeout: TimeInterval = 30
    private static let maxCommits = 1_000
    private static let maxIdentities = 200
    private static let maxSubjectLength = 120
    private static let recordMark: Character = "\u{1E}"
    private static let fieldMark: Character = "\u{1F}"

    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// 이 Mac에서 커밋한 사람의 기록만 읽는다.
    public func commits(in interval: DateInterval) async throws -> [Commit] {
        do {
            _ = try await run(["rev-parse", "--git-dir"])
        } catch GitError.exited {
            throw GitError.notRepository
        }
        // 커밋이 아직 없는 가지에 있어도 다른 가지에는 커밋이 있을 수 있다.
        let branches = try await run(["for-each-ref", "--count=1", "refs/heads"])
        let hasHead = try await succeeds(["rev-parse", "--verify", "--quiet", "HEAD"])
        guard hasHead || branches.nonBlank != nil else { return [] }
        let authors = try await identities().map { "--author=<\($0)>" }
        guard !authors.isEmpty else { throw GitError.unknownAuthor }
        // .mailmap은 메일 주소를 바꿔 보여 주어, 기록에 남은 주소로 찾을 수 없게 한다.
        let output = try await run(
            ["log", "--branches"] + (hasHead ? ["HEAD"] : []) + [
                "--no-merges", "--no-mailmap", "--fixed-strings", "--shortstat", "--no-ext-diff", "--no-textconv",
                "--no-show-signature", "--no-color", "--max-count=\(Self.maxCommits)",
                "--since=@\(Int(interval.start.timeIntervalSince1970))", "--format=%x1e%at%x1f%s%x1f",
            ] + authors)
        return Self.parse(output, in: interval)
    }

    /// 앱은 사용자의 git 설정을 읽을 수 없으므로, 이 Mac에서 한 작업의 기록에서 누구인지 알아낸다.
    private func identities() async throws -> [String] {
        func lines(_ arguments: [String]) async throws -> [String] {
            // 기록이나 설정이 없으면 오류로 끝나므로 빈 것으로 본다.
            do { return try await run(arguments).split(whereSeparator: \.isNewline).map(String.init) } catch GitError.exited { return [] }
        }
        let used = try await lines(
            ["log", "-g", "--no-show-signature", "--no-mailmap", "--max-count=\(Self.maxIdentities)", "--format=%ge", "HEAD"])
        return Set(used + (try await lines(["config", "--local", "user.email"]))).sorted()
    }

    private func succeeds(_ arguments: [String]) async throws -> Bool {
        do { _ = try await run(arguments) } catch GitError.exited { return false }
        return true
    }

    static func parse(_ output: String, in interval: DateInterval) -> [Commit] {
        var seen: Set<String> = []
        return output.split(separator: recordMark).compactMap { record in
            let fields = record.split(separator: fieldMark, omittingEmptySubsequences: false)
            guard fields.count >= 3, let written = TimeInterval(fields[0].trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            let date = Date(timeIntervalSince1970: written)
            // 예전 커밋을 오늘 옮기거나 고쳐도 오늘 한 일로 세지 않도록 처음 쓴 시각을 본다.
            // 커밋을 다른 가지로 옮기면 쓴 시각과 제목이 같은 커밋이 또 생긴다.
            guard date >= interval.start, date < interval.end, seen.insert("\(fields[0]) \(fields[1])").inserted else { return nil }
            func count(_ word: String) -> Int {
                let parts = fields[2].split(whereSeparator: { $0 == "," || $0.isNewline })
                return parts.first { $0.contains(word) }.flatMap { Int($0.split(separator: " ").first ?? "") } ?? 0
            }
            return Commit(
                date: date, subject: String(fields[1]).singleLine(maxLength: maxSubjectLength), files: count("file"),
                added: count("insertion"), removed: count("deletion"))
        }
    }

    private static var program: String? { programs.first(where: FileManager.default.isExecutableFile) }

    private func run(_ arguments: [String]) async throws -> String {
        guard let program = Self.program else { throw GitError.notInstalled }
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: program)
        process.arguments = ["--no-pager", "-c", "protocol.allow=never"] + arguments
        process.environment = Self.environment
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        let data = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            do { try process.run() } catch { throw GitError.failed(error.localizedDescription) }
            // 시작하기 직전에 취소되었으면 아래의 처리기가 이미 지나갔다.
            if Task.isCancelled { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeout, execute: watchdog)
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            watchdog.cancel()
            return data
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard process.terminationReason == .exit else { throw GitError.failed("시간이 너무 오래 걸려 멈췄습니다.") }
        guard process.terminationStatus == 0 else { throw GitError.exited(process.terminationStatus) }
        return String(decoding: data, as: UTF8.self)
    }
}
