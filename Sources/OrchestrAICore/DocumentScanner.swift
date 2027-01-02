import Foundation

/// 폴더를 훑어 새로 생기거나 바뀐 파일만 읽는다. 파일을 바꾸거나 지우지 않는다.
public enum DocumentScanner {
    private static let maxFileSize = 30_000_000
    public static let maxDocuments = 3_000
    /// 폴더 하나에서 담을 글의 크기(바이트). 이보다 많으면 찾는 데 몇 초씩 걸린다.
    private static let maxTextLength = 60_000_000
    private static let partialSize = 20
    private static let ignoredFolders: Set = ["node_modules", "Pods", "DerivedData"]
    private static let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
    ]

    /// 폴더를 열 수 없으면 실패하므로, 부른 쪽은 이전 내용을 그대로 둘 수 있다.
    /// 처음 읽을 때는 오래 걸릴 수 있어, 그때까지 읽은 내용을 `onPartial`로 가끔 넘긴다.
    @concurrent
    public static func scan(
        _ root: URL, folder: String, known: DocumentIndex, onProgress: @Sendable (Int, Int) async -> Void = { _, _ in },
        onPartial: @Sendable ([IndexedDocument]) async -> Void = { _ in }
    ) async throws -> [IndexedDocument] {
        var unseen = Dictionary(known.documents(in: folder).map { ($0.source.path, $0) }) { first, _ in first }
        let (files, isComplete) = try files(in: root)
        var documents: [IndexedDocument] = []
        var textLength = 0
        var readCount = 0
        for (index, (file, path)) in files.enumerated() {
            try Task.checkCancellation()
            let values = try? file.resourceValues(forKeys: keys)
            let stamp = IndexedDocument.Stamp(
                modifiedAt: values?.contentModificationDate ?? .distantPast, size: values?.fileSize ?? 0)
            let old = unseen.removeValue(forKey: path)
            if let old, old.stamp == stamp, old.error?.isLasting ?? true {
                documents.append(old)
                textLength += old.textLength
                continue
            }
            await onProgress(index + 1, files.count)
            let document = try read(
                file, source: DocumentSource(folder: folder, path: path), stamp: stamp, values: values,
                isFull: textLength >= maxTextLength)
            documents.append(document)
            textLength += document.textLength
            readCount += 1
            if readCount.isMultiple(of: partialSize) { await onPartial(documents + unseen.values) }
        }
        // 읽는 도중에 디스크가 빠졌으면 결과를 믿지 않는다.
        try checkOpens(root)
        // 열지 못한 하위 폴더가 있으면, 보이지 않는 파일이 지워졌다고 단정하지 않는다.
        return isComplete ? documents : documents + unseen.values.sorted { $0.source.path < $1.source.path }
    }

    private static func read(
        _ file: URL, source: DocumentSource, stamp: IndexedDocument.Stamp, values: URLResourceValues?,
        isFull: Bool
    ) throws -> IndexedDocument {
        do {
            guard !isOnlineOnly(values) else { throw DocumentError.notDownloaded }
            guard !isFull else { throw DocumentError.folderFull }
            guard stamp.size <= maxFileSize else { throw DocumentError.tooLarge }
            let text = try autoreleasepool { try DocumentReader.text(of: file) }
            return IndexedDocument(source: source, stamp: stamp, chunks: DocumentIndex.chunks(of: text), error: nil)
        } catch let error as CancellationError {
            throw error
        } catch {
            return IndexedDocument(source: source, stamp: stamp, chunks: [], error: error as? DocumentError ?? .unreadable)
        }
    }

    /// 읽으면 내려받기가 시작되므로 건드리지 않는다.
    private static func isOnlineOnly(_ values: URLResourceValues?) -> Bool {
        values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    private static func files(in root: URL) throws -> (files: [(file: URL, path: String)], isComplete: Bool) {
        try checkOpens(root)
        var isComplete = true
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in
                isComplete = false
                return true
            })
        else { throw DocumentError.unreadable }
        var files: [(file: URL, path: String)] = []
        for case let file as URL in walker where files.count < maxDocuments {
            let values = try? file.resourceValues(forKeys: keys)
            if values?.isDirectory == true {
                if ignoredFolders.contains(file.lastPathComponent) { walker.skipDescendants() }
            } else if values?.isRegularFile == true, DocumentReader.supported.contains(file.pathExtension.lowercased()) {
                files.append((file, file.pathComponents.suffix(walker.level).joined(separator: "/")))
            }
        }
        return (files.sorted { $0.path < $1.path }, isComplete)
    }

    /// 없는 폴더를 빈 폴더로 여기지 않게 한다.
    private static func checkOpens(_ root: URL) throws {
        _ = try FileManager.default.contentsOfDirectory(atPath: root.path)
    }
}
