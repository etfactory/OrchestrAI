import Foundation

public enum PluginError: LocalizedError, Equatable {
    case unreadable, tooLarge, unsupportedFormat(Int), badID, badName, badAddress, badFields, badStep, badCaptures, badWidth
    case unknownField(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable: "플러그인 파일을 읽지 못했습니다. JSON 형식과 빠진 항목이 없는지 확인해 주세요."
        case .tooLarge: "플러그인 파일이 너무 큽니다. 20KB까지 쓸 수 있습니다."
        case .unsupportedFormat(let format): "이 버전은 format \(format)을 지원하지 않습니다."
        case .badID: "id에는 영어 소문자, 숫자, -만 40자까지 쓸 수 있습니다."
        case .badName: "name은 줄바꿈 없이 1자에서 40자까지 쓸 수 있습니다."
        case .badAddress: "url에는 https로 시작하는 공개 웹사이트 주소만 쓸 수 있습니다. 한글 주소는 xn--으로 시작하는 표기로 적어 주세요."
        case .badFields: "fields에는 읽을 항목을 1개에서 10개까지 적어 주세요."
        case .badStep: "steps에는 click이나 waitFor 중 하나씩, 10개까지 쓸 수 있습니다. contains는 waitFor와, refreshes는 click과 함께 씁니다."
        case .badCaptures: "captures에는 서로 다른 name과 element를 적은 항목을 10개까지, hide에는 선택자를 20개까지 쓸 수 있습니다."
        case .badWidth: "width는 320에서 1600까지 쓸 수 있습니다."
        case .unknownField(let name): "{\(name)}은 fields에 없는 항목입니다."
        }
    }
}

/// 어느 페이지에서 무엇을 읽어 어떻게 보여 줄지 적은 설명서. 실행할 코드는 담지 않는다.
public struct PluginManifest: Codable, Equatable, Identifiable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public let click: String?
        public let waitFor: String?
        public let contains: String?
        /// 누른 뒤에 새로 채워져야 하는 곳. 먼저 보낸 요청의 늦은 답이 새 내용을 덮어쓰지 않게 한다.
        public let refreshes: [String]?

        fileprivate var isValid: Bool {
            (click == nil) != (waitFor == nil) && (contains == nil || waitFor != nil)
                && (refreshes.map { click != nil && (1...PluginManifest.maxCount).contains($0.count) } ?? true)
        }
    }

    public struct Card: Codable, Equatable, Sendable {
        let title: String
        let body: String
    }

    /// 사진으로 남길 부분. 탭을 눌러야 보이는 부분이면 click에 그 탭을 적는다.
    public struct Capture: Codable, Equatable, Sendable {
        public let name: String
        public let element: String
        public let click: String?
    }

    private static let format = 1
    private static let maxHidden = 20
    private static let widths = 320...1_600
    /// 휴대전화와 비슷한 너비.
    private static let defaultWidth = 480
    /// 좁으면 글을 숨기는 사이트가 많아 데스크톱 너비로 연다.
    private static let watchWidth = 1_280
    private static let maxSize = 20_000
    private static let maxNameLength = 40
    private static let maxCount = 10
    private static let maxValueLength = 300
    private static let privateSuffixes: Set = ["local", "localhost", "internal", "lan", "home", "arpa"]
    private static let addressField = "url"

    public let format: Int
    public let id: String
    public let name: String
    public let about: String?
    public let url: URL
    public let steps: [Step]?
    /// 항목 이름과, 페이지에서 그 글을 찾을 CSS 선택자.
    public let fields: [String: String]
    let card: Card
    let copy: String?
    let width: Int?
    /// 사진을 찍기 전에 숨길 부분.
    public let hide: [String]?
    public let captures: [Capture]?
    /// 페이지의 글 전체를 읽는다. 움직이는 부분이 있어도 기다리는 시간이 끝나면 그때의 글을 쓴다.
    private let watches: Bool?

    private static let watchedField = "page"

    /// 바뀌는지 지켜볼 페이지의 설명서.
    init(watching url: URL) throws {
        let json: [String: Any] = [
            "format": Self.format, "id": "watch", "name": "페이지", "url": url.absoluteString, "width": Self.watchWidth,
            "fields": [Self.watchedField: "body"], "card": ["title": "", "body": ""], "watches": true,
        ]
        try self.init(json: JSONSerialization.data(withJSONObject: json))
    }

    public var isWatch: Bool { watches == true }
    public func watchedText(in content: PageContent) -> String { content.values[Self.watchedField] ?? "" }

    public init(json: Data) throws {
        guard json.count <= Self.maxSize else { throw PluginError.tooLarge }
        guard let manifest = try? JSONDecoder().decode(PluginManifest.self, from: json) else { throw PluginError.unreadable }
        try manifest.validate()
        self = manifest
    }

    /// 페이지를 여는 너비. 사진의 너비도 이것을 따른다.
    public var pageWidth: Int { width ?? Self.defaultWidth }
    public var hasCopy: Bool { copy != nil }
    public var hasCaptures: Bool { !(captures ?? []).isEmpty }
    public var host: String { url.host()?.lowercased() ?? "" }

    /// 페이지가 스스로 다른 사이트로 옮겨 가지 못하게 한다.
    public func allowsNavigation(to target: URL?) -> Bool {
        guard target?.scheme == "https", let targetHost = target?.host()?.lowercased() else { return false }
        // 지켜보는 페이지는 주소창의 주소를 그대로 받으므로 www가 붙거나 빠진 같은 사이트까지 허용한다.
        return targetHost == host || (isWatch && (targetHost == "www." + host || "www." + targetHost == host))
    }

    public func cardTitle(_ values: [String: String]) -> String { fill(card.title, with: values) }
    public func cardBody(_ values: [String: String]) -> String { fill(card.body, with: values) }
    public func copyText(_ values: [String: String]) -> String? { copy.map { fill($0, with: values) } }

    /// 페이지의 글은 한 줄로 다듬어 넣는다. 그 글에 {이름}이 들어 있어도 다시 채우지 않는다.
    private func fill(_ template: String, with values: [String: String]) -> String {
        template.replacing(Self.placeholder) { match in
            let name = String(match.1)
            return name == Self.addressField
                ? url.absoluteString : (values[name] ?? "").singleLine(maxLength: Self.maxValueLength)
        }
    }

    private static var placeholder: Regex<(Substring, Substring)> { /\{([^{}]+)\}/ }

    private func validate() throws {
        guard format == Self.format else { throw PluginError.unsupportedFormat(format) }
        guard id.wholeMatch(of: /[a-z0-9-]{1,40}/) != nil else { throw PluginError.badID }
        guard Self.isPlainName(name) else { throw PluginError.badName }
        guard isPublicWebsite else { throw PluginError.badAddress }
        guard (1...Self.maxCount).contains(fields.count), fields.allSatisfy({ $0.key.nonBlank != nil && $0.value.nonBlank != nil })
        else { throw PluginError.badFields }
        guard (steps ?? []).count <= Self.maxCount, (steps ?? []).allSatisfy(\.isValid) else { throw PluginError.badStep }
        guard Self.widths.contains(pageWidth) else { throw PluginError.badWidth }
        let captures = captures ?? []
        guard captures.count <= Self.maxCount, Set(captures.map { $0.name.fileName.lowercased() }).count == captures.count,
            captures.allSatisfy({ Self.isPlainName($0.name) && $0.element.nonBlank != nil }),
            (hide ?? []).count <= Self.maxHidden
        else { throw PluginError.badCaptures }
        for match in [card.title, card.body, copy ?? ""].flatMap({ $0.matches(of: Self.placeholder) }) {
            let name = String(match.1)
            guard name == Self.addressField || fields[name] != nil else { throw PluginError.unknownField(name) }
        }
    }

    /// 숨은 글자가 있으면 연결할 곳을 확인하는 문장을 다르게 보이게 만들 수 있다.
    private static func isPlainName(_ name: String) -> Bool {
        name.nonBlank != nil && name == name.singleLine(maxLength: maxNameLength)
    }

    /// 공유기나 프린터처럼 집 안에 있는 기기의 주소를 막는다.
    private var isPublicWebsite: Bool {
        // 맨 끝이 글자로 시작해야 하므로 숫자 주소와 점으로 끝나는 주소도 걸러진다.
        guard url.scheme == "https", url.user() == nil, let match = host.wholeMatch(of: /[a-z0-9.-]+\.([a-z][a-z0-9-]*)/)
        else { return false }
        return !Self.privateSuffixes.contains(String(match.1))
    }
}
