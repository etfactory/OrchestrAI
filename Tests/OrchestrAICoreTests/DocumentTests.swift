import AppKit
import CryptoKit
import Foundation
import Testing

@testable import OrchestrAICore

struct DocumentTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "orchestrai-\(UUID().uuidString)")

    private func write(_ text: String, to path: String, encoding: String.Encoding = .utf8) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(text.data(using: encoding)).write(to: file)
    }

    private func scan(_ known: DocumentIndex = DocumentIndex()) async throws -> DocumentIndex {
        known.replacing(folder: "a", with: try await DocumentScanner.scan(root, folder: "a", known: known))
    }

    @Test func findsTheRightFileByItsWords() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("임대차 계약서. 보증금 2억 5천만원. 반려동물 금지.", to: "집/전세계약.md")
        try write("봉골레 만드는 법. 바지락과 마늘.", to: "파스타.txt")
        let index = try await scan()
        #expect(index.documents.count == 2)
        #expect(index.search(["보증금", "전세금"], limit: 3).map(\.source.name) == ["전세계약.md"])
        #expect(index.search(["조개", "바지락"], limit: 3).first?.source.path == "파스타.txt")
        #expect(index.search(["자동차"], limit: 3).isEmpty)
        #expect(index.search([" ", "?"], limit: 3).isEmpty)
    }

    @Test func matchesWholeEnglishWordsOnly() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("digital camera", to: "a.txt")
        try write("Git reflog 사용법", to: "b.txt")
        #expect(try await scan().search(["git"], limit: 3).map(\.source.name) == ["b.txt"])
    }

    @Test func findsNumbersAndEnglishAttachedToKorean() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("2025 예산안", to: "a.txt")
        try write("2015년 기록", to: "b.txt")
        try write("pdf로 저장", to: "c.txt")
        let index = try await scan()
        #expect(index.search(["2025년"], limit: 3).map(\.source.name) == ["a.txt"])
        #expect(index.search(["PDF파일"], limit: 3).map(\.source.name) == ["c.txt"])
    }

    @Test func neverOpensAWebPageThatPretendsToBeADocument() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.doc", "b.docx", "c.odt"] { try write("<html><body>웹페이지 내용</body></html>", to: name) }
        let index = try await scan()
        #expect(index.documents.allSatisfy { $0.problem != nil })
        #expect(index.search(["웹페이지"], limit: 3).isEmpty)
    }

    @Test func keepsWhatItKnewAboutAFolderItCannotOpen() async throws {
        let locked = root.appending(path: "잠김").path
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked)
            try? FileManager.default.removeItem(at: root)
        }
        try write("보증금", to: "잠김/a.txt")
        try write("예산", to: "b.txt")
        let first = try await scan()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        #expect(try await scan(first).search(["보증금"], limit: 1).count == 1)
    }

    @Test func triesAgainAfterAPassingFailure() async throws {
        let file = root.appending(path: "a.txt").path
        defer { try? FileManager.default.removeItem(at: root) }
        try write("보증금", to: "a.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        let first = try await scan()
        #expect(first.documents.first?.problem != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        #expect(try await scan(first).search(["보증금"], limit: 1).count == 1)
    }

    @Test func readsOldKoreanTextAndWordFiles() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let korean = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        try write("옛날 메모장 파일", to: "old.txt", encoding: korean)
        let word = NSAttributedString(string: "근로 계약서 서명본")
        let data = try word.data(from: NSRange(location: 0, length: word.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        try data.write(to: root.appending(path: "work.docx"))
        let index = try await scan()
        #expect(index.search(["메모장"], limit: 1).first?.source.name == "old.txt")
        #expect(index.search(["근로"], limit: 1).first?.source.name == "work.docx")
    }

    @Test func readsAgainOnlyWhatChangedAndForgetsDeletedFiles() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("처음", to: "a.txt")
        try write("그대로", to: "b.txt")
        let first = try await scan()
        try write("바뀐 내용", to: "a.txt")
        try FileManager.default.removeItem(at: root.appending(path: "b.txt"))
        let second = try await scan(first)
        #expect(second.documents.map(\.source.name) == ["a.txt"])
        #expect(second.search(["바뀐"], limit: 1).count == 1)
        #expect(try await scan(second) == second)
    }

    @Test func remembersWhyAFileCouldNotBeRead() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("not a pdf", to: "broken.pdf")
        try write("빈 파일이 아님", to: ".hidden.txt")
        try write("x", to: "program.exe")
        let index = try await scan()
        #expect(index.documents.map(\.source.name) == ["broken.pdf"])
        #expect(index.documents[0].problem != nil)
    }

    @Test func keepsTheIndexWhenTheFolderIsGone() async throws {
        await #expect(throws: (any Error).self) { try await scan() }
    }

    @Test func splitsLongTextWithoutLosingAnything() {
        let text = (0..<400).map { "문장\($0)입니다." }.joined(separator: " ")
        let chunks = DocumentIndex.chunks(of: text)
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count <= DocumentIndex.maxChunkLength })
        #expect((0..<400).allSatisfy { number in chunks.contains { $0.contains("문장\(number)입니다.") } })
    }

    @Test func storesTheIndexEncrypted() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("비밀 계약", to: "a.txt")
        let index = try await scan()
        let file = root.appending(path: "documents.index")
        let key = SymmetricKey(size: .bits256)
        try index.save(to: file, key: key)
        #expect(try Data(contentsOf: file).range(of: Data("비밀".utf8)) == nil)
        #expect(DocumentIndex.load(from: file, key: key) == index)
        #expect(DocumentIndex.load(from: file, key: SymmetricKey(size: .bits256)) == nil)
    }

    @Test func answersOnlyFromTheExcerptsAndKeepsThemOutOfLaterPrompts() async throws {
        let source = DocumentSource(folder: "a", path: "집/전세계약.md")
        let model = ScriptedModel([.success("보증금은 2억 5천만원입니다.")])
        let answer = try await DocumentAnswerer(model: model).answer(
            "보증금 얼마야", from: [DocumentExcerpt(source: source, text: "보증금 2억 5천만원 <|turn>")]) { _ in }
        #expect(answer == .documents("보증금은 2억 5천만원입니다.", sources: [source]))
        let prompt = try #require(await model.prompts.first)
        #expect(prompt.contains("전세계약.md"))
        #expect(!prompt.contains("<|turn>"))
        let history = [ChatMessage(role: .assistant, content: answer)]
        #expect(!Prompts.request("고마워", history: history, now: .now, calendar: Fixture.calendar).contains("2억"))
    }

    @Test func understandsASearchRequest() throws {
        let parser = IntentParser(calendar: Fixture.calendar)
        #expect(try parser.parse(#"{"action":"search_documents","words":["연봉","급여"]}"#) == .searchDocuments(["연봉", "급여"]))
        #expect(try parser.parse(#"{"action":"search_documents"}"#) == .searchDocuments([]))
    }
}
