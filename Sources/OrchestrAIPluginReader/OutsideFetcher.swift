import Foundation
import OrchestrAICore

/// 날씨와 헤드라인을 가져온다. 주소는 모두 코드에 적혀 있고, 쿠키와 기록은 남기지 않는다.
struct OutsideFetcher: Sendable {
    private struct Failure: Error {}
    private static let timeout: TimeInterval = 15
    private static let maxBytes = 3_000_000
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = Self.timeout
        // 기본값에는 앱 이름과 macOS 버전이 들어간다.
        configuration.httpAdditionalHeaders = ["User-Agent": "RSSReader/1.0"]
        session = URLSession(configuration: configuration)
    }

    func fetch(_ request: OutsideRequest) async -> OutsideReport {
        defer { session.finishTasksAndInvalidate() }
        async let weather = weather(in: request.region)
        let news = await withTaskGroup(of: (NewsSource, [Headline]).self) { group in
            for source in request.sources { group.addTask { (source, await headlines(from: source)) } }
            var arrived: [NewsSource: [Headline]] = [:]
            for await (source, headlines) in group { arrived[source] = headlines }
            return arrived
        }
        let today = await weather
        let weatherProblem = request.region != nil && today == nil ? ["날씨를 가져오지 못했습니다."] : []
        let missing = request.sources.filter { news[$0, default: []].isEmpty }
        // 먼저 도착한 순서가 아니라 고른 순서대로 보여 준다.
        return OutsideReport(
            region: request.region, weather: today, headlines: request.sources.flatMap { news[$0, default: []] },
            problems: weatherProblem + missing.map { "\($0.title) 헤드라인을 가져오지 못했습니다." })
    }

    private func weather(in region: Region?) async -> Weather? {
        guard let region, let data = try? await data(from: region.weatherAddress) else { return nil }
        return Weather(json: data)
    }

    private func headlines(from source: NewsSource) async -> [Headline] {
        (try? await data(from: source.address)).map { FeedParser.headlines(in: $0, from: source) } ?? []
    }

    private func data(from address: URL) async throws -> Data {
        let (bytes, response) = try await session.bytes(from: address)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure() }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.maxBytes else { throw Failure() }
            data.append(byte)
        }
        return data
    }
}
