import Foundation
import Testing

@testable import OrchestrAICore

struct RegionTests {
    private static let list: RegionList = {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return RegionList(text: (try? String(contentsOf: root.appending(path: "Support/Regions.tsv"), encoding: .utf8)) ?? "")
    }()

    private func names(_ query: String) -> [String] { Self.list.search(query, limit: 8).map(\.name) }

    @Test(arguments: [
        ("애월읍", "제주특별자치도 제주시 애월읍"), ("역삼1동", "서울특별시 강남구 역삼1동"), ("역삼동", "서울특별시 강남구 역삼1동"),
        ("서울시 강남구", "서울특별시 강남구"), ("강남", "서울특별시 강남구"), ("수원", "경기도 수원시"), ("경남 창원시", "경상남도 창원시"),
        ("수원 장안", "경기도 수원시 장안구"), ("  가평   가평읍 ", "경기도 가평군 가평읍"), ("백령면", "인천광역시 옹진군 백령면"),
        ("서울", "서울특별시"),
    ])
    func findsTownsByTheNamesPeopleUse(query: String, expected: String) { #expect(names(query).first == expected) }

    @Test func showsEveryTownWithTheSameName() {
        #expect(names("신사동").contains("서울특별시 강남구 신사동"))
        #expect(names("신사동").contains("서울특별시 은평구 신사1동"))
        #expect(names("가좌동").first?.hasSuffix(" 가좌동") == true)
        #expect(names("인천 가좌동").count == 4)
        #expect(Set(names("가야동")).isSuperset(of: ["부산광역시 부산진구 가야제1동", "부산광역시 부산진구 가야2동"]))
        #expect(names("역삼1동") == ["서울특별시 강남구 역삼1동"])
        #expect(names("").isEmpty)
        #expect(names("123").isEmpty)
        #expect(names("없는동네").isEmpty)
    }

    @Test func sendsOnlyARoughPosition() throws {
        let region = try #require(Self.list.search("역삼1동", limit: 1).first)
        #expect(region.title == "강남구 역삼1동")
        #expect(region.weatherAddress.host() == "api.open-meteo.com")
        #expect(region.weatherAddress.query()?.contains("latitude=37.5&longitude=127.04") == true)
        #expect(!region.weatherAddress.absoluteString.contains("%EC"))
    }
}
