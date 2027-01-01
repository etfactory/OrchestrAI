import Foundation

public enum ChatStoreError: LocalizedError {
    case unreadable(backup: String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let backup): "저장된 대화를 읽지 못했습니다. 기존 파일은 \(backup)에 보관했습니다."
        }
    }
}

/// Keeps the library in one local JSON file.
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
            // Move it aside so that the next save cannot overwrite it.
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
