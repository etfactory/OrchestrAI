import Foundation

/// 파일의 내용을 보고 이름과 넣을 폴더를 제안한다. 파일은 건드리지 않는다.
public struct FileNamer: Sendable {
    private struct Payload: Decodable {
        let folder: String
        let name: String
        let summary: String
    }

    private static let other = "기타"
    /// 글이 없는 파일은 종류로 나눈다.
    private static let kinds: [(folder: String, extensions: Set<String>)] = [
        ("설치 파일", ["dmg", "pkg", "iso", "exe", "msi"]), ("압축 파일", ["zip", "gz", "tar", "7z", "rar", "xz"]),
        ("동영상과 소리", ["mp4", "mov", "mkv", "avi", "mp3", "m4a", "wav", "aac", "flac"]),
        ("사진", ["png", "jpg", "jpeg", "heic", "tiff", "gif", "webp", "svg"]),
    ]
    static let topics = ["계약과 증명서", "영수증과 청구서", "업무", "공부와 자료", "사진"]
    public static let folders = topics + kinds.map(\.folder).filter { !topics.contains($0) } + [other]
    private static let maxFolders = 30
    private static let maxSummaryLength = 100
    private static let maxTokens = 200
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    /// 읽을 글이 없으면 `text`는 nil. `folders`는 이미 있는 하위 폴더다.
    public func propose(name: String, stamp: FileStamp, text: String?, folders: [String]) async throws -> FileProposal {
        let base = (name as NSString).deletingPathExtension
        let kind = (name as NSString).pathExtension.lowercased()
        guard let text else {
            let folder = Self.kinds.first { $0.extensions.contains(kind) }?.folder ?? Self.other
            return FileProposal(name: name, stamp: stamp, folder: folder, newName: base, summary: "")
        }
        let known = folders.prefix(Self.maxFolders) + Self.topics.filter { !folders.contains($0) } + [Self.other]
        let output = try await model.respond(
            instructions: Prompts.fileNaming, prompt: Prompts.file(name: name, text: text, folders: Array(known)),
            maxTokens: Self.maxTokens)
        try Task.checkCancellation()
        guard let payload = try? JSONExtractor.decode(Payload.self, from: output), known.contains(payload.folder) else {
            return FileProposal(name: name, stamp: stamp, folder: Self.other, newName: base, summary: "")
        }
        let written = payload.name.fileName
        // 모델이 확장자까지 쓰는 일이 있다.
        let newName = written.lowercased().hasSuffix("." + kind) ? String(written.dropLast(kind.count + 1)) : written
        return FileProposal(
            name: name, stamp: stamp, folder: payload.folder, newName: newName.nonBlank ?? base,
            summary: payload.summary.singleLine(maxLength: Self.maxSummaryLength))
    }
}
