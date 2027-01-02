import Foundation
import Testing

@testable import OrchestrAICore

struct FileTidyTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "orchestrai-\(UUID().uuidString)")
    private let later = Date.now + 3_600

    private func write(_ text: String, to path: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func read(_ path: String) -> String? { try? String(contentsOf: root.appending(path: path), encoding: .utf8) }

    private func proposal(_ name: String, folder: String = "영수증과 청구서", newName: String = "새 이름") throws -> FileProposal {
        let stamp = try #require(try TidyFolder.list(root, now: later).files[name])
        return FileProposal(name: name, stamp: stamp, folder: folder, newName: newName, summary: "")
    }

    @Test func listsOnlyFinishedFilesAtTheTop() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["a.pdf", ".hidden", "b.crdownload", "영수증/c.pdf"] { try write("x", to: path) }
        try FileManager.default.createSymbolicLink(at: root.appending(path: "link.pdf"), withDestinationURL: URL(filePath: "/etc/hosts"))
        let list = try TidyFolder.list(root, now: later)
        #expect(list.files.keys.sorted() == ["a.pdf"])
        #expect(list.folders == ["영수증"])
        // 방금 바뀐 파일은 아직 쓰는 중일 수 있다.
        #expect(try TidyFolder.list(root, now: .now).files.isEmpty)
    }

    @Test func movesWithoutOverwritingAndMovesBack() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("새것", to: "a.pdf")
        try write("원래 있던 것", to: "영수증과 청구서/새 이름.pdf")
        let file = try proposal("a.pdf")
        let path = try TidyFolder.move(file, as: file.newName, into: file.folder, root: root)
        #expect(path == "영수증과 청구서/새 이름 2.pdf")
        #expect(read(path) == "새것")
        #expect(read("영수증과 청구서/새 이름.pdf") == "원래 있던 것")
        try TidyFolder.moveBack(file, from: path, root: root)
        #expect(read("a.pdf") == "새것")
        #expect(read(path) == nil)
    }

    @Test func neverLeavesTheChosenFolder() throws {
        let outside = root.appendingPathExtension("outside")
        defer { [root, outside].forEach { try? FileManager.default.removeItem(at: $0) } }
        try write("x", to: "a.pdf")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appending(path: "밖"), withDestinationURL: outside)
        let file = try proposal("a.pdf")
        #expect(throws: (any Error).self) { try TidyFolder.move(file, as: "b", into: "밖", root: root) }
        let path = try TidyFolder.move(file, as: "../../b", into: "../..", root: root)
        #expect(path.split(separator: "/").count == 2)
        #expect(read(path) == "x")
    }

    @Test func refusesAFileThatChangedOrCannotReturn() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("x", to: "a.pdf")
        let file = try proposal("a.pdf")
        try write("바뀐 내용", to: "a.pdf")
        #expect(throws: TidyError.changed) { try TidyFolder.move(file, as: "b", into: "기타", root: root) }
        #expect(read("a.pdf") == "바뀐 내용")
    }

    @Test func movesBackOnlyTheFileItMoved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("x", to: "a.pdf")
        let file = try proposal("a.pdf")
        let path = try TidyFolder.move(file, as: "b", into: "기타", root: root)
        #expect(throws: TidyError.missing) { try TidyFolder.moveBack(file, from: "기타/none.pdf", root: root) }
        #expect(throws: TidyError.missing) { try TidyFolder.moveBack(file, from: "기타/../기타/b.pdf", root: root) }
        try write("새 파일", to: "a.pdf")
        #expect(throws: TidyError.nameTaken) { try TidyFolder.moveBack(file, from: path, root: root) }
        try FileManager.default.removeItem(at: root.appending(path: "a.pdf"))
        try write("같은 자리에 들어온 다른 파일", to: path)
        #expect(throws: TidyError.changedSinceMove) { try TidyFolder.moveBack(file, from: path, root: root) }
        #expect(read(path) == "같은 자리에 들어온 다른 파일")
    }

    @Test func keepsExistingFolderNamesAndUnchangedFileNames() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let long = String(repeating: "긴이름", count: 25)
        try write("x", to: "\(long).pdf")
        try write("x", to: "2026:세금  자료/old.pdf")
        let file = try proposal("\(long).pdf", folder: "2026:세금  자료", newName: long)
        #expect(try TidyFolder.move(file, as: long, into: file.folder, root: root) == "2026:세금  자료/\(long).pdf")
        #expect(try TidyFolder.list(root, now: later).folders == ["2026:세금  자료"])
    }

    @Test func proposesASafeNameInAKnownFolder() async throws {
        let stamp = FileStamp(modifiedAt: .now, size: 1)
        let model = ScriptedModel([
            .success(#"{"folder":"영수증과 청구서","name":"2026-04-12 하이마트/세탁기.pdf","summary":"세탁기 영수증"}"#),
            .success(#"{"folder":"/etc","name":"..","summary":"x"}"#), .success("모르겠습니다"),
        ])
        let namer = FileNamer(model: model)
        let first = try await namer.propose(name: "scan.pdf", stamp: stamp, text: "영수증", folders: [])
        #expect(first.folder == "영수증과 청구서")
        #expect(first.newName == "2026-04-12 하이마트-세탁기")
        for _ in 0..<2 {
            let odd = try await namer.propose(name: "scan.pdf", stamp: stamp, text: "글", folders: [])
            #expect(odd.folder == "기타")
            #expect(odd.newName == "scan")
        }
        // 글이 없는 파일은 모델을 부르지 않고 종류로 나눈다.
        let installer = try await namer.propose(name: "App.dmg", stamp: stamp, text: nil, folders: [])
        #expect(installer.folder == "설치 파일")
        #expect(installer.newName == "App")
        #expect(await model.prompts.count == 3)
    }

    @Test func remembersDecisionsWhileTheFileStays() throws {
        let stamp = FileStamp(modifiedAt: .now, size: 1)
        let files = ["a", "b", "c"].map { FileProposal(name: $0, stamp: stamp, folder: "기타", newName: $0, summary: "") }
        let now = Date.now
        let library = files.reduce(ChatLibrary()) { $0.adding($1) }
            .settlingFile(files[0].id, as: .dismissed).settlingFile(files[1].id, as: .moved(to: "기타/b", at: now))
        #expect(library.waitingFiles.map(\.name) == ["c"])
        #expect(!library.needsProposal("a", stamp: stamp))
        #expect(library.needsProposal("a", stamp: FileStamp(modifiedAt: now, size: 2)))
        #expect(library.keepingFiles(present: ["a": stamp], now: now).files.map(\.name) == ["a", "b"])
        #expect(library.keepingFiles(present: [:], now: now + 8 * 86_400).files.isEmpty)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8)).files.isEmpty)
    }
}

struct AttachmentTests {
    @Test func refusesHugeAndUnknownFiles() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "orchestrai-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
        // 자리만 차지하고 디스크는 쓰지 않는 큰 파일.
        try FileHandle(forWritingTo: file).truncate(atOffset: 100_000_000)
        await #expect(throws: DocumentError.tooLarge) { try await AttachmentReader.text(of: file) }
        await #expect(throws: DocumentError.unsupported) { try await AttachmentReader.text(of: URL(filePath: "/tmp/a.hwp")) }
    }

    @Test func answersAShortDocumentAtOnce() async throws {
        let model = ScriptedModel([.success("요약입니다.")])
        let answer = try await AttachmentReader(model: model).answer("요약해줘", text: "본문", name: "a.pdf") { _ in } onText: { _ in }
        #expect(answer == .documents("요약입니다.", sources: [DocumentSource(folder: nil, path: "a.pdf")]))
        #expect(await model.prompts.count == 1)
    }

    @Test func looksAtRelatedPartsFirstAndReadsEverythingWhenTheAnswerIsNotThere() async throws {
        let text = String(repeating: "일반 조항입니다. ", count: 500) + "위약금은 150만원이다. " + String(repeating: "기타 조항입니다. ", count: 500)
        let quick = ScriptedModel([.success("150만원입니다.")])
        _ = try await AttachmentReader(model: quick).answer("위약금 얼마야", text: text, name: "a") { _ in } onText: { _ in }
        #expect(await quick.prompts.count == 1)
        #expect(await quick.prompts[0].contains("150만원"))
        #expect(await quick.prompts[0].count < 2_500)
        let slow = ScriptedModel(Array(repeating: .success(Prompts.notInDocument), count: 5))
        _ = try await AttachmentReader(model: slow).answer("위약금 얼마야", text: text, name: "a") { _ in } onText: { _ in
            // 전체를 읽기 전에는 찾지 못했다는 말을 보여 주지 않는다.
            #expect(await slow.prompts.count > 2)
        }
        #expect(await slow.prompts.count > 2)
    }

    @Test func readsALongDocumentInPartsAndSaysWhenItStops() async throws {
        let long = String(repeating: "가나다라 ", count: 20_000)
        let count = AttachmentReader.maxParts + 1
        let model = ScriptedModel(Array(repeating: .success("메모"), count: count))
        let answer = try await AttachmentReader(model: model).answer("요약해줘", text: long, name: "a.pdf") { _ in } onText: { _ in }
        #expect(await model.prompts.count == count)
        guard case .documents(let text, _) = answer else { return #expect(Bool(false)) }
        #expect(text.contains("앞부분"))
    }
}
