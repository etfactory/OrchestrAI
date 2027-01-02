import Foundation
import Observation

enum CaptureFolderError: LocalizedError {
    case notChosen, unavailable, taken, noImages

    var errorDescription: String? {
        switch self {
        case .notChosen: "플러그인 탭의 카드에서 사진을 저장할 폴더를 골라 주세요."
        case .unavailable: "사진 폴더를 열 수 없습니다. 플러그인 탭의 카드에서 폴더를 다시 골라 주세요."
        case .taken: "다른 플러그인이 쓰는 폴더입니다. 사진이 섞이지 않도록 다른 폴더를 골라 주세요."
        case .noImages: "이 폴더에 저장된 사진이 없습니다. 플러그인 탭에서 새로 고침을 눌러 주세요."
        }
    }
}

/// 사용자가 고른 폴더. 다시 실행해도 기억한다. 플러그인의 사진 폴더와 문서 폴더를 이름을 달리해 따로 기억한다.
@MainActor
@Observable
final class ChosenFolders {
    private let key: String
    private var bookmarks: [String: Data] {
        didSet { UserDefaults.standard.set(bookmarks, forKey: key) }
    }
    /// 지금 열 수 있는 폴더의 위치.
    private(set) var paths: [String: String] = [:]
    /// 열 수 없는 폴더까지 포함한 번호.
    var ids: [String] { bookmarks.keys.sorted() }

    init(key: String) {
        self.key = key
        bookmarks = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        paths = Dictionary(uniqueKeysWithValues: bookmarks.keys.compactMap { id in
            (try? resolve(id)).map { (id, $0.path) }
        })
    }

    func choose(_ folder: URL, for id: String) throws {
        guard !paths.contains(where: { $0.key != id && $0.value == folder.path }) else { throw CaptureFolderError.taken }
        let bookmark = try folder.bookmarkData(options: .withSecurityScope)
        bookmarks = bookmarks.merging([id: bookmark]) { _, new in new }
        paths = paths.merging([id: folder.path]) { _, new in new }
    }

    /// 폴더와 사진은 그대로 두고 기억만 지운다.
    func forget(_ id: String) {
        bookmarks = bookmarks.filter { $0.key != id }
        paths = paths.filter { $0.key != id }
    }

    func use<Value: Sendable>(_ id: String, _ work: @Sendable (URL) async throws -> Value) async throws -> Value {
        let folder = try resolve(id)
        guard folder.startAccessingSecurityScopedResource() else { throw CaptureFolderError.unavailable }
        defer { folder.stopAccessingSecurityScopedResource() }
        return try await work(folder)
    }

    private func resolve(_ id: String) throws -> URL {
        guard let bookmark = bookmarks[id] else { throw CaptureFolderError.notChosen }
        var isStale = false
        // 폴더를 휴지통에 버려도 계속 따라가므로 따로 막는다.
        guard let folder = try? URL(
            resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
            bookmarkDataIsStale: &isStale), !folder.pathComponents.contains(".Trash")
        else { throw CaptureFolderError.unavailable }
        if isStale, folder.startAccessingSecurityScopedResource() {
            defer { folder.stopAccessingSecurityScopedResource() }
            try choose(folder, for: id)
        }
        return folder
    }
}
