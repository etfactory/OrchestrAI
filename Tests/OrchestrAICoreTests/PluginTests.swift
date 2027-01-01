import Foundation
import Testing
@testable import OrchestrAICore

private func manifest(
    _ changes: [String: Any] = [:], removing key: String? = nil
) throws -> PluginManifest {
    var json: [String: Any] = [
        "format": 1, "id": "sample", "name": "예제", "url": "https://example.com/today", "fields": ["title": "h1"],
        "card": ["title": "{title}", "body": "본문"], "copy": "{title}\n{url}",
    ]
    json.merge(changes) { _, new in new }
    if let key { json[key] = nil }
    return try PluginManifest(json: JSONSerialization.data(withJSONObject: json))
}

struct PluginManifestTests {
    @Test func bundledExampleIsValid() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let example = try PluginManifest(json: Data(contentsOf: root.appending(path: "plugins/example.json")))
        #expect(example.host == "www.iana.org")
        #expect(example.hasCaptures)
    }

    @Test(arguments: [
        "http://example.com", "file:///etc/hosts", "https://localhost/a", "https://192.168.0.1", "https://[::1]/",
        "https://printer.local", "https://router", "https://user:pw@example.com",
        "https://localhost./", "https://a.localhost", "https://printer.local.", "https://0x7f.0.0.1", "https://한글.kr",
    ])
    func refusesAddressesThatAreNotPublicWebsites(url: String) {
        #expect(throws: PluginError.badAddress) { try manifest(["url": url]) }
    }

    @Test func explainsWhatIsWrong() {
        #expect(throws: PluginError.unreadable) { try PluginManifest(json: Data("{".utf8)) }
        #expect(throws: PluginError.unreadable) { try manifest(removing: "fields") }
        #expect(throws: PluginError.unsupportedFormat(2)) { try manifest(["format": 2]) }
        #expect(throws: PluginError.badID) { try manifest(["id": "../나쁜 이름"]) }
        #expect(throws: PluginError.badFields) { try manifest(["fields": [String: String]()]) }
        #expect(throws: PluginError.unknownField("없는것")) { try manifest(["copy": "{없는것}"]) }
        #expect(throws: PluginError.badStep) { try manifest(["steps": [["click": "a", "waitFor": "b"]]]) }
        #expect(throws: PluginError.badStep) { try manifest(["steps": [["contains": "b"]]]) }
        #expect(throws: PluginError.badStep) { try manifest(["steps": [["waitFor": "a", "refreshes": ["b"]]]]) }
        #expect(throws: PluginError.badStep) { try manifest(["steps": [["click": "a", "refreshes": [String]()]]]) }
        #expect(throws: PluginError.badName) { try manifest(["name": "가\n나"]) }
        #expect(throws: PluginError.tooLarge) { try manifest(["about": String(repeating: "가", count: 20_000)]) }
    }

    @Test(arguments: [("글", "글"), ("a/b", "a-b"), ("Verse", "verse"), ("글", "\u{07}")])
    func refusesCapturesThatWouldShareAFile(first: String, second: String) {
        #expect(throws: PluginError.badCaptures) {
            try manifest(["captures": [["name": first, "element": "a"], ["name": second, "element": "b"]]])
        }
    }

    @Test func opensThePageAtTheChosenWidth() throws {
        #expect(try manifest().pageWidth == 480)
        #expect(try manifest(["width": 800]).pageWidth == 800)
        #expect(throws: PluginError.badWidth) { try manifest(["width": 319]) }
        #expect(throws: PluginError.badWidth) { try manifest(["width": 1601]) }
    }

    @Test func comparesTheHostWithoutCase() throws {
        #expect(try manifest(["url": "https://WWW.Example.com"]).allowsNavigation(to: URL(string: "https://www.example.com/")))
    }

    @Test(arguments: [
        ("https://example.com/other", true), ("https://example.com:8443/", true), ("https://EXAMPLE.com/", true), ("https://evil.com/", false),
        ("https://example.com.evil.com/", false), ("http://example.com/", false),
    ])
    func staysOnItsOwnSite(url: String, expected: Bool) throws {
        #expect(try manifest().allowsNavigation(to: URL(string: url)) == expected)
    }

    @Test func fillsTemplatesOnceAndCleansPageText() throws {
        let plugin = try manifest(["fields": ["title": "h1", "body": "p"], "card": ["title": "{title}", "body": "{body}"]])
        let values = ["title": "가\n나\u{202E}", "body": "{title}"]
        #expect(plugin.cardTitle(values) == "가 나")
        #expect(plugin.cardBody(values) == "{title}")
        #expect(plugin.copyText(values) == "가 나\nhttps://example.com/today")
        #expect(try manifest(removing: "copy").copyText(values) == nil)
    }
}

struct PageContentTests {
    @Test func savesImagesByDayInsideTheChosenFolder() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = PageContent.imageFolder(in: root, date: Fixture.date(2027, 1, 2, 8), calendar: Fixture.calendar)
        #expect(folder.path == root.appending(path: "2027-01-02").path)
        for text in ["처음", "다시"] {
            let image = PageContent.Image(name: "../1 본문", png: Data(text.utf8))
            try PageContent(values: [:], images: [image]).saveImages(to: folder)
        }
        #expect(try String(contentsOf: folder.appending(path: "-.-1 본문.png"), encoding: .utf8) == "다시")
    }
}

struct PluginLibraryTests {
    private let now = Fixture.date(2027, 1, 2, 8)

    private func due(_ library: ChatLibrary, at date: Date) -> [String] {
        library.pluginsToRefresh(at: date, minuteOfDay: 5 * 60, calendar: Fixture.calendar).map(\.id)
    }

    @Test func refreshesOnceADayAndRetriesLaterAfterAFailure() throws {
        let plugin = try manifest()
        let new = ChatLibrary().installing(plugin)
        #expect(due(new, at: now) == ["sample"])
        let done = new.recording(.success(["title": "제목"]), for: plugin, now: now)
        #expect(due(done, at: now + 3_600).isEmpty)
        #expect(due(done, at: Fixture.date(2027, 1, 3, 4)).isEmpty)
        #expect(due(done, at: Fixture.date(2027, 1, 3, 5)) == ["sample"])
        let failed = done.recording(.failure(.init(reason: "오류")), for: plugin, now: now + 86_400)
        #expect(due(failed, at: now + 86_400 + 60).isEmpty)
        #expect(due(failed, at: now + 86_400 + 1_800) == ["sample"])
        #expect(failed.plugins[0].values == ["title": "제목"])
        #expect(failed.plugins[0].problem == "오류")
    }

    @Test func readsAgainAtTheChosenTimeAfterAnEarlierReadThatDay() throws {
        let plugin = try manifest()
        let early = Fixture.date(2027, 1, 2, 1)
        let read = ChatLibrary().installing(plugin).recording(.success(["title": "제목"]), for: plugin, now: early)
        #expect(due(read, at: Fixture.date(2027, 1, 2, 4)).isEmpty)
        #expect(due(read, at: Fixture.date(2027, 1, 2, 5)) == ["sample"])
    }

    @Test func aPluginThatIsOffStaysQuiet() throws {
        #expect(try due(ChatLibrary().installing(manifest()).switchingPlugin("sample", on: false), at: now).isEmpty)
    }

    @Test func installingAgainReplacesAndDropsLateResultsOfTheOldOne() throws {
        let old = try manifest()
        let new = try manifest(["url": "https://example.org"])
        let library = ChatLibrary().installing(old).installing(new)
        #expect(library.plugins.map(\.manifest.host) == ["example.org"])
        #expect(library.recording(.success(["title": "옛것"]), for: old, now: now) == library)
        #expect(library.removingPlugin("sample").plugins.isEmpty)
    }

    @Test func survivesSavingAndOpensOlderFiles() throws {
        let library = ChatLibrary().installing(try manifest())
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8)).plugins.isEmpty)
    }
}
