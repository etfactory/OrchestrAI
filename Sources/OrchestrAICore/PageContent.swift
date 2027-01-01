import Foundation

/// 플러그인 도우미가 페이지에서 가져온 것.
public struct PageContent: Codable, Equatable, Sendable {
    public struct Image: Codable, Equatable, Sendable {
        let name: String
        public let png: Data

        public init(name: String, png: Data) {
            self.name = name
            self.png = png
        }
    }

    public let values: [String: String]
    public let images: [Image]

    public init(values: [String: String], images: [Image]) {
        self.values = values
        self.images = images
    }

    /// 사진을 둘 곳. 고른 폴더를 날짜로 나눈다.
    public static func imageFolder(in root: URL, date: Date, calendar: Calendar) -> URL {
        root.appending(path: date.numericDay(calendar: calendar))
    }

    /// 같은 날 다시 가져오면 그날의 사진을 새것으로 바꾼다.
    public func saveImages(to folder: URL) throws {
        guard !images.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for image in images {
            try image.png.write(to: folder.appending(path: "\(image.name.fileName).png"), options: .atomic)
        }
    }
}

extension String {
    /// 폴더를 벗어나거나 숨김 파일이 되지 않는 이름.
    var fileName: String {
        let name = replacing(/[\/:\\]/, with: "-").singleLine(maxLength: 60)
        return name.hasPrefix(".") ? "-" + name.dropFirst() : name
    }
}
