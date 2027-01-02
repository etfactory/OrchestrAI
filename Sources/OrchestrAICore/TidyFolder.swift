import Foundation

enum TidyError: LocalizedError {
    case changed, missing, nameTaken, badFolder, changedSinceMove

    var errorDescription: String? {
        switch self {
        case .changed: "그사이에 파일이 바뀌었거나 사라져 옮기지 않았습니다. 다시 살펴봐 주세요."
        case .missing: "옮긴 파일을 찾을 수 없습니다. 다른 곳으로 옮겼거나 지웠을 수 있습니다."
        case .nameTaken: "원래 자리에 같은 이름의 파일이 있어 되돌리지 않았습니다."
        case .changedSinceMove: "옮긴 뒤에 파일이 바뀌어 되돌리지 않았습니다. Finder에서 직접 옮겨 주세요."
        case .badFolder: "그 이름의 폴더로는 옮길 수 없습니다."
        }
    }
}

/// 정리할 폴더. 파일은 이 폴더의 바로 아래와 그 하위 폴더 사이에서만 옮긴다. 지우거나 덮어쓰지 않는다.
public enum TidyFolder {
    public struct Listing: Sendable {
        /// 살펴볼 수 있는 파일.
        public let files: [String: FileStamp]
        public let folders: [String]
    }

    private static let unfinished: Set = ["crdownload", "part", "download", "partial", "tmp"]
    /// 아직 받거나 쓰는 중인 파일을 건드리지 않는다.
    private static let settleTime: TimeInterval = 2 * 60
    private static let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey,
    ]

    public static func list(_ root: URL, now: Date) throws -> Listing {
        let items = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        var files: [String: FileStamp] = [:]
        var folders: [String] = []
        for item in items {
            let values = try item.resourceValues(forKeys: keys)
            if values.isDirectory == true, values.isPackage != true {
                folders.append(item.lastPathComponent)
            } else if values.isRegularFile == true, !unfinished.contains(item.pathExtension.lowercased()) {
                let stamp = FileStamp(values)
                if now.timeIntervalSince(stamp.modifiedAt) >= settleTime { files[item.lastPathComponent] = stamp }
            }
        }
        return Listing(files: files, folders: folders.sorted())
    }

    /// 옮긴 위치를 `root`를 기준으로 돌려준다.
    public static func move(_ file: FileProposal, as newName: String, into folder: String, root: URL) throws -> String {
        let source = root.appending(path: file.name)
        guard stamp(of: source) == file.stamp else { throw TidyError.changed }
        // 이미 있는 폴더의 이름은 그대로 쓰고, 새로 만들 때만 다듬는다.
        guard let folder = isDirectSubfolder(folder, of: root) ? folder : folder.fileName.nonBlank
        else { throw TidyError.badFolder }
        let home = root.appending(path: folder)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        guard isDirectSubfolder(folder, of: root) else { throw TidyError.badFolder }

        let oldBase = (file.name as NSString).deletingPathExtension
        let base = newName == oldBase ? oldBase : newName.fileName.nonBlank ?? oldBase
        let suffix = file.fileExtension.isEmpty ? "" : "." + file.fileExtension
        var name = base + suffix
        var number = 2
        while FileManager.default.fileExists(atPath: home.appending(path: name).path) {
            name = "\(base) \(number)\(suffix)"
            number += 1
        }
        // 그사이 같은 이름이 생겨도 덮어쓰지 않고 실패한다.
        try FileManager.default.moveItem(at: source, to: home.appending(path: name))
        return "\(folder)/\(name)"
    }

    /// `path`는 `move`가 돌려준 위치다. 그 자리에 다른 파일이 들어왔으면 건드리지 않는다.
    public static func moveBack(_ file: FileProposal, from path: String, root: URL) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, isDirectSubfolder(parts[0], of: root) else { throw TidyError.missing }
        let (moved, original) = (root.appending(path: path), root.appending(path: file.name))
        guard let current = stamp(of: moved) else { throw TidyError.missing }
        guard current == file.stamp else { throw TidyError.changedSinceMove }
        guard !FileManager.default.fileExists(atPath: original.path) else { throw TidyError.nameTaken }
        try FileManager.default.moveItem(at: moved, to: original)
    }

    /// 보통 파일이 아니면 nil.
    private static func stamp(of file: URL) -> FileStamp? {
        guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
        return FileStamp(values)
    }

    /// 다른 곳을 가리키는 링크는 폴더로 치지 않는다.
    private static func isDirectSubfolder(_ name: String, of root: URL) -> Bool {
        guard !name.contains("/"), !["", ".", ".."].contains(name),
            let values = try? root.appending(path: name).resourceValues(forKeys: keys)
        else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }
}
