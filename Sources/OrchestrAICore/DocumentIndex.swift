import CryptoKit
import Foundation

/// 사용자가 고른 폴더 안의 파일 하나.
public struct DocumentSource: Codable, Hashable, Sendable {
    public let folder: String
    /// 고른 폴더를 기준으로 한 위치.
    public let path: String

    public init(folder: String, path: String) {
        self.folder = folder
        self.path = path
    }

    public var name: String { (path as NSString).lastPathComponent }
}

public struct IndexedDocument: Codable, Equatable, Sendable {
    /// 파일이 바뀌었는지 알아보는 값.
    struct Stamp: Codable, Equatable {
        let modifiedAt: Date
        let size: Int
    }

    public let source: DocumentSource
    let stamp: Stamp
    let chunks: [String]
    let error: DocumentError?

    /// 읽지 못한 이유.
    public var problem: String? { error?.localizedDescription }
    var textLength: Int { chunks.reduce(0) { $0 + $1.utf8.count } }
}

public struct DocumentExcerpt: Equatable, Sendable {
    public let source: DocumentSource
    public let text: String
}

/// 폴더에서 읽은 글을 나누어 담고, 낱말로 찾는다.
public struct DocumentIndex: Codable, Equatable, Sendable {
    static let maxChunkLength = 600
    private static let overlap = 80
    private static let maxExcerptsPerDocument = 3
    public let documents: [IndexedDocument]

    public init(documents: [IndexedDocument] = []) { self.documents = documents }

    public func replacing(folder: String, with documents: [IndexedDocument]) -> DocumentIndex {
        DocumentIndex(documents: self.documents.filter { $0.source.folder != folder } + documents)
    }

    public func documents(in folder: String) -> [IndexedDocument] { documents.filter { $0.source.folder == folder } }

    // MARK: 저장

    public func save(to file: URL, key: SymmetricKey) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try LibraryCipher.seal(self, with: key).write(to: file, options: .atomic)
    }

    /// 폴더를 다시 읽으면 되므로, 열지 못하면 없는 것으로 본다.
    public static func load(from file: URL, key: SymmetricKey) -> DocumentIndex? {
        guard let sealed = try? Data(contentsOf: file), let json = try? LibraryCipher.open(sealed, with: key) else { return nil }
        return try? JSONDecoder().decode(DocumentIndex.self, from: json)
    }

    // MARK: 찾기

    /// 드물게 나오는 낱말이 많이 들어 있는 부분부터 돌려준다 (BM25).
    public func search(_ words: [String], limit: Int) -> [DocumentExcerpt] {
        let terms = Array(Set(words.flatMap(Self.terms)))
        guard !terms.isEmpty else { return [] }
        let entries = documents.flatMap { document in
            document.chunks.map { chunk in
                let text = Self.searchable(document.source.path + "\n" + chunk)
                return (excerpt: DocumentExcerpt(source: document.source, text: chunk), length: Double(text.count),
                    counts: terms.map { Double(Self.count(of: $0, in: text)) })
            }
        }
        guard !entries.isEmpty else { return [] }
        let total = Double(entries.count)
        let averageLength = entries.map(\.length).reduce(0, +) / total
        let weights = terms.indices.map { term in
            let holders = Double(entries.count { $0.counts[term] > 0 })
            return log(1 + (total - holders + 0.5) / (holders + 0.5))
        }
        let ranked = entries.map { entry in
            let score = terms.indices.reduce(0.0) { sum, term in
                let count = entry.counts[term]
                return sum + weights[term] * count * 2.2 / (count + 1.2 * (0.25 + 0.75 * entry.length / averageLength))
            }
            return (entry.excerpt, score)
        }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
        return ranked.reduce(into: [DocumentExcerpt]()) { found, excerpt in
            // 긴 문서 하나가 결과를 다 차지하지 않게 한다.
            guard found.count < limit, !found.contains(where: { $0.text == excerpt.text }), found.count(where: { $0.source == excerpt.source }) < Self.maxExcerptsPerDocument
            else { return }
            found.append(excerpt)
        }
    }

    /// 한글은 조사가 붙어도 찾도록 두 글자씩 나누고, 영어와 숫자는 낱말 그대로 쓴다.
    private static func terms(of word: String) -> [[UInt8]] {
        normalized(word).split { !$0.isLetter && !$0.isNumber }.flatMap { part -> [String] in
            let letters = Array(part)
            // "2025년"이나 "PDF파일"은 숫자와 영어를 한글에서 떼어 낸다.
            let runs = letters.reduce(into: [[Character]]()) { runs, letter in
                if runs.last?.last?.isASCII == letter.isASCII { runs[runs.count - 1].append(letter) } else { runs.append([letter]) }
            }
            return runs.flatMap { run -> [String] in
                if run[0].isASCII { return [String(run)] }
                // 숫자에 붙은 "년", "원" 같은 한 글자는 거의 모든 문서에 나온다.
                guard run.count > 1 else { return runs.count == 1 ? [String(run)] : [] }
                return zip(run, run.dropFirst()).map { String([$0, $1]) }
            }
        }.map { Array($0.utf8) }
    }

    private static func normalized(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }
    private static func searchable(_ text: String) -> [UInt8] { Array(normalized(text).utf8) }

    /// "git"이 "digital"에서 나오지 않도록, 영어와 숫자는 낱말 전체가 같을 때만 센다.
    private static func count(of term: [UInt8], in text: [UInt8]) -> Int {
        let isWord = term.allSatisfy { $0 < 0x80 }
        return text.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return 0 }
            var offset = 0
            var found = 0
            while offset + term.count <= bytes.count,
                let match = memmem(base + offset, bytes.count - offset, term, term.count) {
                let start = base.distance(to: match)
                let end = start + term.count
                if !isWord || !((start > 0 && isASCIIWord(bytes[start - 1])) || (end < bytes.count && isASCIIWord(bytes[end]))) {
                    found += 1
                }
                offset = end
            }
            return found
        }
    }

    private static func isASCIIWord(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x61...0x7A).contains(byte)
    }

    /// 잘린 자리의 문장도 찾을 수 있도록 조금씩 겹쳐 나눈다.
    static func chunks(of text: String) -> [String] {
        var rest = Substring(text)
        var chunks: [String] = []
        while let limit = rest.index(rest.startIndex, offsetBy: maxChunkLength, limitedBy: rest.endIndex), limit < rest.endIndex {
            // 되도록 낱말 중간에서 자르지 않는다.
            let half = rest.index(rest.startIndex, offsetBy: maxChunkLength / 2)
            let end = rest[half..<limit].lastIndex(where: \.isWhitespace) ?? limit
            chunks.append(String(rest[..<end]))
            rest = rest[rest.index(end, offsetBy: -overlap)...]
        }
        return (chunks + [String(rest)]).compactMap(\.nonBlank)
    }
}
