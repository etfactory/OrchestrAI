import Foundation

/// 날씨를 볼 지역. 도우미에는 주소가 아니라 이 이름만 넘기므로 정해진 곳에만 연결된다.
public enum Region: String, CaseIterable, Codable, Sendable {
    case seoul, busan, daegu, incheon, gwangju, daejeon, ulsan, sejong, suwon, chuncheon, gangneung, cheongju, jeonju, mokpo, pohang, changwon, jeju

    public var title: String { place.title }

    public var weatherAddress: URL {
        var address = URLComponents()
        (address.scheme, address.host, address.path) = ("https", "api.open-meteo.com", "/v1/forecast")
        address.queryItems = [
            .init(name: "latitude", value: "\(place.latitude)"), .init(name: "longitude", value: "\(place.longitude)"),
            .init(name: "current", value: "temperature_2m,weather_code"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "Asia/Seoul"), .init(name: "forecast_days", value: "1"),
        ]
        return address.url!
    }

    private var place: (title: String, latitude: Double, longitude: Double) {
        switch self {
        case .seoul: ("서울", 37.57, 126.98)
        case .busan: ("부산", 35.18, 129.08)
        case .daegu: ("대구", 35.87, 128.60)
        case .incheon: ("인천", 37.46, 126.71)
        case .gwangju: ("광주", 35.16, 126.85)
        case .daejeon: ("대전", 36.35, 127.38)
        case .ulsan: ("울산", 35.54, 129.31)
        case .sejong: ("세종", 36.48, 127.29)
        case .suwon: ("수원", 37.26, 127.03)
        case .chuncheon: ("춘천", 37.88, 127.73)
        case .gangneung: ("강릉", 37.75, 128.88)
        case .cheongju: ("청주", 36.64, 127.49)
        case .jeonju: ("전주", 35.82, 127.15)
        case .mokpo: ("목포", 34.81, 126.39)
        case .pohang: ("포항", 36.02, 129.34)
        case .changwon: ("창원", 35.23, 128.68)
        case .jeju: ("제주", 33.50, 126.53)
        }
    }
}

/// 헤드라인을 받을 언론사. 자동으로 읽어도 되도록 언론사가 직접 제공하는 RSS만 쓴다.
public enum NewsSource: String, CaseIterable, Codable, Sendable {
    case sbs, yonhap, hani, khan, etnews

    public var title: String {
        switch self {
        case .sbs: "SBS"
        case .yonhap: "연합뉴스"
        case .hani: "한겨레"
        case .khan: "경향신문"
        case .etnews: "전자신문"
        }
    }

    public var address: URL {
        let address = switch self {
        case .sbs: "https://news.sbs.co.kr/news/headlineRssFeed.do?plink=RSSREADER"
        case .yonhap: "https://www.yna.co.kr/rss/news.xml"
        case .hani: "https://www.hani.co.kr/rss"
        case .khan: "https://www.khan.co.kr/rss/rssdata/total_news.xml"
        case .etnews: "https://rss.etnews.com/Section901.xml"
        }
        return URL(string: address)!
    }
}

/// 도우미에게 넘기는 것의 전부.
public struct OutsideRequest: Codable, Equatable, Sendable {
    public let region: Region?
    public let sources: [NewsSource]

    public init(region: Region?, sources: [NewsSource]) {
        self.region = region
        self.sources = sources
    }

    public var isEmpty: Bool { region == nil && sources.isEmpty }
}

public struct Weather: Codable, Equatable, Sendable {
    private struct Reply: Decodable {
        struct Current: Decodable { let temperature_2m: Double }
        struct Daily: Decodable {
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
            let precipitation_probability_max: [Int?]
        }
        let current: Current
        let daily: Daily
    }

    let code: Int
    let now: Int
    let high: Int
    let low: Int
    let rainChance: Int?

    /// 날씨 서비스의 답을 읽는다. 모르는 모양이면 nil.
    public init?(json: Data) {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: json), let code = reply.daily.weather_code.first,
            let high = reply.daily.temperature_2m_max.first.flatMap(Self.degrees),
            let low = reply.daily.temperature_2m_min.first.flatMap(Self.degrees), let now = Self.degrees(reply.current.temperature_2m)
        else { return nil }
        self.code = code
        self.now = now
        self.high = high
        self.low = low
        rainChance = reply.daily.precipitation_probability_max.first ?? nil
    }

    private static func degrees(_ value: Double) -> Int? { Int(exactly: value.rounded()) }

    public var nowText: String { "지금 \(now)°" }

    public var todayText: String {
        ([sky, "최저 \(low)° 최고 \(high)°"] + (rainChance.map { ["강수 확률 \($0)%"] } ?? [])).joined(separator: ", ")
    }

    /// 세계기상기구의 날씨 번호.
    private var sky: String {
        switch code {
        case 0: "맑음"
        case 1, 2: "구름 조금"
        case 3: "흐림"
        case 45, 48: "안개"
        case 51...57: "이슬비"
        case 66, 67: "어는 비"
        case 61...65, 80...82: "비"
        case 71...77, 85, 86: "눈"
        case 95...99: "천둥번개"
        default: "날씨 정보 없음"
        }
    }

    public var symbol: String {
        switch code {
        case 0: "sun.max"
        case 1, 2: "cloud.sun"
        case 45, 48: "cloud.fog"
        case 51...67, 80...82: "cloud.rain"
        case 71...77, 85, 86: "cloud.snow"
        case 95...99: "cloud.bolt.rain"
        default: "cloud"
        }
    }
}

public struct Headline: Codable, Equatable, Sendable {
    public let title: String
    public let link: URL
    public let source: NewsSource
}

/// 도우미가 가져온 것. 일부만 실패하면 나머지는 그대로 보여 준다.
public struct OutsideReport: Codable, Equatable, Sendable {
    /// 날씨를 가져온 지역. 지역을 바꾸는 동안 예전 날씨에 새 이름이 붙지 않게 한다.
    public let region: Region?
    public let weather: Weather?
    public let headlines: [Headline]
    public let problems: [String]

    public init(region: Region? = nil, weather: Weather? = nil, headlines: [Headline] = [], problems: [String] = []) {
        self.region = region
        self.weather = weather
        self.headlines = headlines
        self.problems = problems
    }
}

/// RSS에서 제목과 주소만 꺼낸다. 본문은 읽지 않는다.
public final class FeedParser: NSObject, XMLParserDelegate {
    private static let maxHeadlines = 5
    private static let maxTitleLength = 120
    private static let entities = [("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]

    private let source: NewsSource
    private var headlines: [Headline] = []
    private var isInItem = false
    private var element = ""
    private var texts: [String: String] = [:]

    private init(source: NewsSource) { self.source = source }

    public static func headlines(in data: Data, from source: NewsSource) -> [Headline] {
        let reader = FeedParser(source: source)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // 중간에 깨진 문서라도 그때까지 읽은 제목은 쓴다. 충분히 읽고 멈춰도 false가 온다.
        _ = parser.parse()
        return reader.headlines
    }

    public func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        if name == "item" { (isInItem, texts) = (true, [:]) }
        element = name
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) { add(string) }
    public func parser(_ parser: XMLParser, foundCDATA block: Data) { add(String(decoding: block, as: UTF8.self)) }

    private func add(_ text: String) {
        if isInItem, element == "title" || element == "link" { texts[element, default: ""] += text }
    }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        element = ""
        guard name == "item" else { return }
        isInItem = false
        let title = Self.entities.reduce(texts["title"] ?? "") { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .singleLine(maxLength: Self.maxTitleLength)
        let address = (texts["link"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = URL(string: address), link.scheme == "https", title.nonBlank != nil,
            !headlines.contains(where: { $0.title == title || $0.link == link })
        else { return }
        headlines.append(Headline(title: title, link: link, source: source))
        if headlines.count >= Self.maxHeadlines { parser.abortParsing() }
    }
}
