import CryptoKit
import Foundation

public enum ChatStoreError: LocalizedError, Equatable {
    case unreadable(backup: String)
    case wrongKey

    public var errorDescription: String? {
        switch self {
        case .unreadable(let backup): "저장된 대화를 읽지 못했습니다. 기존 파일은 \(backup)에 보관했습니다."
        case .wrongKey: "저장된 대화를 잠근 열쇠가 키체인의 열쇠와 다르거나, 파일이 손상되었습니다."
        }
    }
}

/// 전체 내용을 이 Mac의 파일 하나에 암호화해 보관한다.
public struct ChatStore: Sendable {
    /// 암호화한 파일의 첫머리. 이전 버전이 남긴 JSON 파일과 구분한다.
    private static let header = Data("OrchestrAI-1\n".utf8)

    private let file: URL
    private let key: SymmetricKey

    public init(file: URL, key: SymmetricKey) {
        self.file = file
        self.key = key
    }

    public static func isEncrypted(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: header.count)) == header
    }

    public func load() throws -> ChatLibrary {
        guard FileManager.default.fileExists(atPath: file.path) else { return ChatLibrary() }
        let stored = try Data(contentsOf: file)
        let isEncrypted = stored.starts(with: Self.header)
        let json = isEncrypted ? try decrypt(stored.dropFirst(Self.header.count)) : stored
        guard let library = try? JSONDecoder().decode(ChatLibrary.self, from: json) else {
            // 다음에 저장할 때 덮어쓰지 않도록 따로 옮겨 둔다.
            let backup = backupFile(isEncrypted: isEncrypted)
            try FileManager.default.moveItem(at: file, to: backup)
            throw ChatStoreError.unreadable(backup: backup.lastPathComponent)
        }
        // 지금 다시 쓰지 못해도 읽은 대화는 보여 준다. 다음에 저장할 때 다시 암호화하고, 그때도 안 되면 알린다.
        if !isEncrypted { try? save(library) }
        return library
    }

    public func save(_ library: ChatLibrary) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (Self.header + LibraryCipher.seal(library, with: key)).write(to: file, options: .atomic)
    }

    /// 파일을 통째로 새 내용으로 바꾼다. 잘못 골랐거나 잃은 열쇠를 되찾을 때를 위해 사본을 남긴다.
    public func replaceKeepingCopy(with library: ChatLibrary) throws {
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.copyItem(at: file, to: backupFile(isEncrypted: Self.isEncrypted(file)))
        }
        try save(library)
    }

    private func backupFile(isEncrypted: Bool) -> URL {
        file.deletingLastPathComponent()
            .appending(path: "library-\(UUID().uuidString).backup.\(isEncrypted ? "locked" : "json")")
    }

    private func decrypt(_ data: Data) throws -> Data {
        do {
            return try LibraryCipher.open(data, with: key)
        } catch {
            throw ChatStoreError.wrongKey
        }
    }
}
