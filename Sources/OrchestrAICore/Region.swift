import Foundation

/// 날씨를 볼 지역. 위치는 약 1km 단위라 자세한 주소가 드러나지 않는다.
public struct Region: Codable, Hashable, Sendable {
    /// "서울특별시 강남구 역삼1동"처럼 적은 이름.
    public let name: String
    let latitude: Double
    let longitude: Double

    /// 같은 이름의 동이 많아 앞의 이름까지 보여 준다.
    public var title: String { name.split(separator: " ").suffix(2).joined(separator: " ") }

    public var weatherAddress: URL {
        var address = URLComponents()
        (address.scheme, address.host, address.path) = ("https", "api.open-meteo.com", "/v1/forecast")
        address.queryItems = [
            .init(name: "latitude", value: "\(latitude)"), .init(name: "longitude", value: "\(longitude)"),
            .init(name: "current", value: "temperature_2m,weather_code"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "Asia/Seoul"), .init(name: "forecast_days", value: "1"),
        ]
        return address.url!
    }
}

/// 전국의 시도, 시군구, 읍면동. 앱에 든 목록에서 찾으므로 검색어는 밖으로 나가지 않는다.
public struct RegionList: Sendable {
    private struct Entry {
        let region: Region
        let parts: [String]
        /// 번호를 뺀 이름. 글자를 칠 때마다 만들면 느려서 미리 만들어 둔다.
        let plainParts: [String]
    }

    /// 목록의 이름과 다르게 부르는 말.
    private static let otherNames = [
        "서울시": "서울", "부산시": "부산", "대구시": "대구", "인천시": "인천", "대전시": "대전", "울산시": "울산", "광주광역시": "광주",
        "강원도": "강원", "전라북도": "전북", "전북도": "전북", "전라남도": "전남", "전남도": "전남", "제주도": "제주",
        "충북": "충청북", "충남": "충청남", "경북": "경상북", "경남": "경상남",
    ]
    private let entries: [Entry]

    /// 한 줄에 이름, 위도, 경도를 탭으로 나눈 글.
    public init(text: String) {
        entries = text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t")
            guard fields.count == 3, let latitude = Double(fields[1]), let longitude = Double(fields[2]) else { return nil }
            let region = Region(name: String(fields[0]), latitude: latitude, longitude: longitude)
            let parts = region.name.split(separator: " ").map(String.init)
            return Entry(region: region, parts: parts, plainParts: parts.map(Self.plain))
        }
    }

    /// 띄어 쓴 낱말이 모두 들어간 곳. 끝 이름이 검색어와 같은 곳, 그 이름으로 시작하는 곳, 넓은 곳 순서로 보여 준다.
    public func search(_ query: String, limit: Int) -> [Region] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.otherNames[String($0)] ?? String($0) }
        guard let last = words.last else { return [] }
        // "역삼동"으로도 역삼1동과 역삼2동을 찾을 수 있게 번호를 빼고 견준다. 번호를 적었으면 그대로 찾는 것이 먼저다.
        let hasNumber = words.contains { Self.plain($0) != $0 }
        let exact = hasNumber ? matches(words, in: \.parts) : []
        let found = exact.isEmpty ? matches(words.map(Self.plain), in: \.plainParts) : exact
        let plainLast = Self.plain(last)
        func rank(_ entry: Entry) -> Int {
            let name = entry.parts.last ?? ""
            return name == last ? 0 : name.hasPrefix(last) ? 1 : entry.plainParts.last == plainLast ? 2 : 3
        }
        return found.map { ($0, rank($0)) }
            .sorted { ($0.1, $0.0.parts.count, $0.0.region.name) < ($1.1, $1.0.parts.count, $1.0.region.name) }
            .prefix(limit).map(\.0.region)
    }

    /// "가야제1동"과 "수성2·3가동"에서 번호를 뺀 이름.
    private static func plain(_ name: String) -> String {
        let letters = Array(name)
        return String(letters.indices.filter { index in
            let isOrdinal = letters[index] == "제" && letters.indices.contains(index + 1) && letters[index + 1].isNumber
            return !isOrdinal && !letters[index].isNumber && !".,·".contains(letters[index])
        }.map { letters[$0] })
    }

    private func matches(_ words: [String], in parts: KeyPath<Entry, [String]>) -> [Entry] {
        guard words.allSatisfy({ !$0.isEmpty }) else { return [] }
        return entries.filter { entry in words.allSatisfy { word in entry[keyPath: parts].contains { $0.contains(word) } } }
    }
}
