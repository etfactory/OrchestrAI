import Foundation
import Testing

@testable import OrchestrAICore

struct OutsideNewsTests {
    private func weather(code: Int = 3, chance: String = "40") -> Weather? {
        Weather(json: Data("""
            {"current":{"temperature_2m":-5.4,"weather_code":0},"daily":{"weather_code":[\(code)],
            "temperature_2m_max":[-3.8],"temperature_2m_min":[-9.7],"precipitation_probability_max":[\(chance)]}}
            """.utf8))
    }

    @Test func describesTheWeather() {
        #expect(weather()?.todayText == "흐림, 최저 -10° 최고 -4°, 강수 확률 40%")
        #expect(weather()?.nowText == "지금 -5°")
        #expect(weather(code: 73, chance: "null")?.todayText == "눈, 최저 -10° 최고 -4°")
        #expect(Weather(json: Data("{}".utf8)) == nil)
    }

    @Test func connectsOnlyToSecureAddresses() {
        #expect(NewsSource.allCases.allSatisfy { $0.address.scheme == "https" })
        #expect(Region.allCases.allSatisfy { $0.weatherAddress.host() == "api.open-meteo.com" })
        #expect(Region.seoul.weatherAddress.query()?.contains("latitude=37.57&longitude=126.98") == true)
    }

    @Test func readsOnlyTitlesAndSecureLinks() {
        let feed = """
            <rss><channel><title>언론사</title><link>https://example.com</link>
            <item><title><![CDATA[[속보] 첫 &quot;소식&quot;]]></title><link> https://example.com/1 </link><description>본문</description></item>
            <item><title>둘째 &amp;
             소식</title><link><![CDATA[https://example.com/2?a=1&b=2]]></link></item>
            <item><title>둘째 &amp; 소식</title><link>https://example.com/3</link></item>
            <item><title>나쁜 주소</title><link>javascript:alert(1)</link></item>
            <item><title> </title><link>https://example.com/4</link></item>
            </channel></rss>
            """
        let headlines = FeedParser.headlines(in: Data(feed.utf8), from: .sbs)
        #expect(headlines.map(\.title) == ["[속보] 첫 \"소식\"", "둘째 & 소식"])
        #expect(headlines.map(\.link.absoluteString) == ["https://example.com/1", "https://example.com/2?a=1&b=2"])
    }

    @Test func keepsTheFirstFewHeadlinesEvenFromABrokenFeed() {
        let items = (1...9).map { "<item><title>소식 \($0)</title><link>https://example.com/\($0)</link></item>" }.joined()
        #expect(FeedParser.headlines(in: Data("<rss>\(items)</rss>".utf8), from: .hani).count == 5)
        #expect(FeedParser.headlines(in: Data("<rss>\(items.prefix(150))".utf8), from: .hani).map(\.title) == ["소식 1", "소식 2"])
        #expect(FeedParser.headlines(in: Data("오류".utf8), from: .hani).isEmpty)
    }
}
