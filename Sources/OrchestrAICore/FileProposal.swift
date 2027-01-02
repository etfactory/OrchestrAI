import Foundation

/// 파일이 바뀌었는지 알아보는 값.
public struct FileStamp: Codable, Equatable, Sendable {
    let modifiedAt: Date
    let size: Int

    public init(modifiedAt: Date, size: Int) {
        self.modifiedAt = modifiedAt
        self.size = size
    }

    init(_ values: URLResourceValues?) {
        self.init(modifiedAt: values?.contentModificationDate ?? .distantPast, size: values?.fileSize ?? 0)
    }
}

/// 파일 하나의 새 이름과 옮길 곳. 사용자가 누르기 전에는 옮기지 않는다.
public struct FileProposal: Codable, Equatable, Identifiable, Sendable {
    public enum Status: Codable, Equatable, Sendable {
        case pending, dismissed
        case moved(to: String, at: Date)
    }

    public let id: UUID
    /// 지금 이름.
    public let name: String
    let stamp: FileStamp
    public let folder: String
    /// 확장자를 뺀 새 이름.
    public let newName: String
    public let summary: String
    public let status: Status

    init(
        id: UUID = UUID(), name: String, stamp: FileStamp, folder: String, newName: String, summary: String,
        status: Status = .pending
    ) {
        self.id = id
        self.name = name
        self.stamp = stamp
        self.folder = folder
        self.newName = newName
        self.summary = summary
        self.status = status
    }

    public var fileExtension: String { (name as NSString).pathExtension }

    fileprivate func with(_ status: Status) -> FileProposal {
        FileProposal(
            id: id, name: name, stamp: stamp, folder: folder, newName: newName, summary: summary, status: status)
    }
}

extension ChatLibrary {
    /// 옮긴 파일을 되돌릴 수 있는 기간.
    private static let undoPeriod: TimeInterval = 7 * 24 * 60 * 60

    public var waitingFiles: [FileProposal] { files.filter { $0.status == .pending } }

    public func adding(_ file: FileProposal) -> ChatLibrary {
        with(files: files.filter { $0.name != file.name || $0.status != .pending } + [file])
    }

    public func settlingFile(_ id: UUID, as status: FileProposal.Status) -> ChatLibrary {
        with(files: files.map { $0.id == id ? $0.with(status) : $0 })
    }

    public func clearingFiles() -> ChatLibrary { with(files: []) }

    /// 같은 파일을 다시 묻지 않는다.
    public func needsProposal(_ name: String, stamp: FileStamp) -> Bool {
        !files.contains { file in
            guard case .moved = file.status else { return file.name == name && file.stamp == stamp }
            return false
        }
    }

    /// 사라지거나 바뀐 파일의 제안은 지우고, 옮긴 기록은 얼마 동안 남긴다.
    public func keepingFiles(present: [String: FileStamp], now: Date) -> ChatLibrary {
        with(files: files.filter { file in
            if case .moved(_, let date) = file.status { return now.timeIntervalSince(date) < Self.undoPeriod }
            return present[file.name] == file.stamp
        })
    }
}
