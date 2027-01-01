import Foundation

public enum ChatStoreError: LocalizedError {
    case unreadable(backup: String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let backup): "저장된 대화를 읽지 못했습니다. 기존 파일은 \(backup)에 보관했습니다."
        }
    }
}

/// 전체 내용을 이 Mac의 JSON 파일 하나에 보관한다.
public struct ChatStore: Sendable {
    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() throws -> ChatLibrary {
        guard FileManager.default.fileExists(atPath: file.path) else { return ChatLibrary() }
        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode(ChatLibrary.self, from: data)
        } catch {
            // 다음에 저장할 때 덮어쓰지 않도록 따로 옮겨 둔다.
            let backup = file.deletingLastPathComponent().appending(path: "library-\(UUID().uuidString).backup.json")
            try FileManager.default.moveItem(at: file, to: backup)
            throw ChatStoreError.unreadable(backup: backup.lastPathComponent)
        }
    }

    public func save(_ library: ChatLibrary) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(library).write(to: file, options: .atomic)
    }
}
