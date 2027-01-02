import AppKit
import Foundation
import PDFKit
import Vision

enum DocumentError: String, Codable, LocalizedError {
    case unreadable, locked, noText, tooLarge, notDownloaded, folderFull, unsupported

    /// 파일이 그대로면 다시 읽어도 결과가 같은 문제.
    var isLasting: Bool { [.locked, .noText, .tooLarge].contains(self) }

    var errorDescription: String? {
        switch self {
        case .unreadable: "파일을 열지 못했습니다."
        case .locked: "암호가 걸려 있습니다."
        case .noText: "글자를 찾지 못했습니다."
        case .tooLarge: "파일이 너무 큽니다."
        case .notDownloaded: "iCloud에만 있어 읽지 않았습니다."
        case .unsupported: "읽을 수 없는 형식입니다. PDF, 워드, 메모장, 마크다운, CSV, 사진, 음성 파일을 읽을 수 있습니다."
        case .folderFull: "폴더에서 읽은 글이 너무 많아 넣지 않았습니다."
        }
    }
}

/// 파일에서 글자만 꺼낸다. 사진과 스캔한 PDF는 이 Mac에서 글자를 알아본다.
enum DocumentReader {
    private static let plain: Set = ["md", "markdown", "txt", "csv"]
    /// 형식을 정해 주지 않으면 이름만 문서인 웹페이지를 WebKit으로 열게 되는데, 그것은 메인 스레드에서만 된다.
    private static let rich: [String: NSAttributedString.DocumentType] = [
        "docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "odt": .openDocument,
    ]
    private static let images: Set = ["png", "jpg", "jpeg", "heic", "tiff"]
    static let maxScannedPages = 30
    private static let maxScanSize = CGSize(width: 1_800, height: 3_600)
    /// 도장이나 쪽 번호만 글자이고 본문은 사진인 쪽을 가려낸다.
    private static let minPageTextLength = 30
    static let maxTextLength = 200_000
    static let supported = plain.union(rich.keys).union(images).union(["pdf"])

    private static let maxFileSize = 30_000_000
    static let statusKeys: Set<URLResourceKey> = [.fileSizeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]

    static func text(of file: URL) throws -> String {
        let kind = file.pathExtension.lowercased()
        guard supported.contains(kind) else { throw DocumentError.unsupported }
        let values = try requireDownloaded(file)
        guard (values.fileSize ?? 0) <= maxFileSize else { throw DocumentError.tooLarge }
        let text = switch kind {
        case "pdf": try pdf(file)
        case _ where images.contains(kind): try recognize(VNImageRequestHandler(url: file))
        case _ where rich[kind] != nil:
            try NSAttributedString(url: file, options: rich[kind].map { [.documentType: $0] } ?? [:], documentAttributes: nil).string
        default: try plainText(Data(contentsOf: file))
        }
        guard let text = text.nonBlank else { throw DocumentError.noText }
        return String(text.prefix(maxTextLength))
    }

    /// iCloud에만 있는 파일은 읽으면 내려받기가 시작되므로 건드리지 않는다.
    @discardableResult
    static func requireDownloaded(_ file: URL) throws -> URLResourceValues {
        let values = try file.resourceValues(forKeys: statusKeys)
        guard values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus != .notDownloaded
        else { throw DocumentError.notDownloaded }
        return values
    }

    /// 예전 윈도우 메모장 파일은 UTF-8이 아니다.
    private static func plainText(_ data: Data) throws -> String {
        let korean = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue))
        let encodings: [String.Encoding] = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
            ? [.utf16] : [.utf8, String.Encoding(rawValue: korean)]
        for encoding in encodings { if let text = String(data: data, encoding: encoding) { return text } }
        throw DocumentError.unreadable
    }

    private static func pdf(_ file: URL) throws -> String {
        guard let document = PDFDocument(url: file) else { throw DocumentError.unreadable }
        guard !document.isLocked else { throw DocumentError.locked }
        var scannedPages = 0
        var pages: [String] = []
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let page = document.page(at: index) else { return }
                let text = page.string ?? ""
                guard text.count < minPageTextLength, scannedPages < maxScannedPages else { return pages.append(text) }
                scannedPages += 1
                let scanned = try recognize(page)
                pages.append(scanned.count > text.count ? scanned : text)
            }
        }
        return pages.joined(separator: "\n")
    }

    private static func recognize(_ page: PDFPage) throws -> String {
        let size = page.bounds(for: .mediaBox).size
        guard size.width > 0, size.height > 0 else { return "" }
        let scale = min(maxScanSize.width / size.width, maxScanSize.height / size.height)
        let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        return try recognize(VNImageRequestHandler(cgImage: image))
    }

    private static func recognize(_ handler: VNImageRequestHandler) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        try handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
