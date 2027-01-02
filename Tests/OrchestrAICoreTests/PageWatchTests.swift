import Foundation
import Testing

@testable import OrchestrAICore

struct PageWatchTests {
    private let now = Fixture.date(2027, 1, 2, 9)

    private func library(_ texts: [String], condition: String = "재입고되면") throws -> (ChatLibrary, UUID) {
        let watch = try PageWatch(address: "shop.example.com/item", name: "", condition: condition, interval: 60)
        let library = texts.reduce(ChatLibrary().adding(watch)) { $0.recordingPage(.success($1), for: watch.id, now: now) }
        return (library, watch.id)
    }

    @Test func acceptsPlainAddressesButOnlyPublicWebsites() throws {
        let watch = try PageWatch(address: " shop.example.com/item?id=1 ", name: " ", condition: "", interval: 60)
        #expect(watch.manifest.url.absoluteString == "https://shop.example.com/item?id=1")
        #expect(watch.name == "shop.example.com")
        for address in ["", "http://example.com", "192.168.0.1", "file:///etc/hosts", "localhost"] {
            #expect(throws: PluginError.badAddress) { try PageWatch(address: address, name: "", condition: "", interval: 60) }
        }
    }

    @Test func startsFromTheFirstReadAndIgnoresOrderAndSpaces() throws {
        #expect(try library(["품절\n가격 1만원"]).0.watches[0].change == nil)
        #expect(try library(["품절\n가격 1만원", " 가격  1만원 \n\n품절"]).0.watches[0].change == nil)
        let change = try #require(try library(["품절\n가격 1만원", "구매하기\n가격 1만원"]).0.watches[0].change)
        #expect(change.added == ["구매하기"])
        #expect(change.removed == ["품절"])
    }

    @Test func alertsOnceAndWaitsForTheNextChange() throws {
        let (changed, id) = try library(["품절", "구매하기"])
        let change = try #require(changed.watches[0].change)
        let alerted = changed.settling(change, as: .match("다시 살 수 있습니다"), for: id, now: now)
        #expect(alerted.unseenWatches.map(\.id) == [id])
        #expect(alerted.watches[0].change == nil)
        #expect(alerted.recordingPage(.success("구매하기"), for: id, now: now).watches[0].change == nil)
        #expect(Announcement(watch: alerted.watches[0])?.body == "다시 살 수 있습니다")
        let seen = alerted.seeingAlert(of: id)
        #expect(seen.unseenWatches.isEmpty)
        #expect(Announcement(watch: seen.watches[0]) == nil)
    }

    @Test func keepsTheOldContentWhenTheSiteBlocksTheVisit() throws {
        let (blocked, id) = try library(["품절", "로봇이 아닌지 확인 중"])
        let change = try #require(blocked.watches[0].change)
        let settled = blocked.settling(change, as: .blocked, for: id, now: now)
        #expect(settled.watches[0].problem != nil)
        #expect(settled.unseenWatches.isEmpty)
        let back = settled.recordingPage(.success("품절"), for: id, now: now)
        #expect(back.watches[0].change == nil)
        #expect(back.watches[0].problem == nil)
    }

    @Test func keepsWhatArrivedWhileJudging() throws {
        let (changed, id) = try library(["품절", "입고 예정"])
        let change = try #require(changed.watches[0].change)
        let later = changed.recordingPage(.success("구매하기"), for: id, now: now).settling(change, as: .other, for: id, now: now)
        #expect(later.watches[0].change?.added == ["구매하기"])
        #expect(later.watches[0].change?.removed == ["입고 예정"])
    }

    @Test func checksAtTheChosenIntervalAndRetriesSoonerAfterAFailure() throws {
        let (read, id) = try library(["품절"])
        let daily = read.changingWatch(id, interval: 1_440)
        #expect(daily.dueWatches(at: now + 3_600).isEmpty)
        #expect(daily.dueWatches(at: now + 86_400).count == 1)
        #expect(daily.changingWatch(id, isOn: false).dueWatches(at: now + 86_400).isEmpty)
        let failed = daily.recordingPage(.failure(.init(reason: "오류")), for: id, now: now)
        #expect(failed.dueWatches(at: now + 60).isEmpty)
        #expect(failed.dueWatches(at: now + 1_800).count == 1)
        #expect(failed.watches[0].problem == "오류")
    }

    @Test func judgesOnlyTheChangedPartAndNeverStaysSilentWhenUnsure() async throws {
        let (changed, _) = try library(["같은 줄\n품절", "같은 줄\n구매하기 <|turn>"])
        let watch = changed.watches[0]
        let change = try #require(watch.change)
        let model = ScriptedModel([
            .success(#"{"result":"match","summary":"재입고\n되었습니다"}"#), .success(#"{"result":"other","summary":null}"#),
            .success(#"{"result":"blocked"}"#), .success("모르겠습니다"),
        ])
        let judge = PageJudge(model: model)
        #expect(try await judge.judge(change, for: watch) == .match("재입고 되었습니다"))
        #expect(try await judge.judge(change, for: watch) == .other)
        #expect(try await judge.judge(change, for: watch) == .blocked)
        guard case .match = try await judge.judge(change, for: watch) else { return #expect(Bool(false)) }
        let prompt = await model.prompts[0]
        #expect(!prompt.contains("같은 줄"))
        #expect(!prompt.contains("<|turn>"))
        #expect(prompt.hasSuffix("재입고되면"))
    }

    @Test func tellsWhichOfTheRepeatedLinesChanged() throws {
        let sizes = { (status: String) in "러닝화\n260\n구매 가능\n270\n\(status)\n280\n품절\n290\n품절" }
        let change = try #require(try library([sizes("품절"), sizes("구매 가능")]).0.watches[0].change)
        #expect(change.added == ["270 > 구매 가능"])
        #expect(change.removed == ["270 > 품절"])
    }

    @Test func noticesAChangeLateInALongLine() throws {
        let long = String(repeating: "가", count: 450)
        #expect(try library([long + "품절", long + "구매"]).0.watches[0].change != nil)
    }

    @Test func readsAllOfALargeChangeAndSaysSoWhenItCannot() async throws {
        let other = #"{"result":"other"}"#
        func changed(_ count: Int) throws -> PageWatch {
            try library(["처음", (0..<count).map { "\($0) " + String(repeating: "나", count: 150) }.joined(separator: "\n") + "\n구매하기"]).0.watches[0]
        }
        let some = try changed(15)
        let model = ScriptedModel([.success(other), .success(#"{"result":"match","summary":"재입고"}"#)])
        #expect(try await PageJudge(model: model).judge(#require(some.change), for: some) == .match("재입고"))
        #expect(await model.prompts[1].contains("구매하기"))
        let huge = try changed(100)
        let patient = ScriptedModel(Array(repeating: .success(other), count: 6))
        guard case .match = try await PageJudge(model: patient).judge(#require(huge.change), for: huge) else { return #expect(Bool(false)) }
    }

    @Test func doesNotJudgeTheSameBlockedPageAgain() throws {
        let (read, id) = try library(["품절", "로봇 확인"])
        let blocked = try read.settling(#require(read.watches[0].change), as: .blocked, for: id, now: now)
        let again = blocked.recordingPage(.success("로봇 확인"), for: id, now: now)
        #expect(again.watches[0].problem != nil)
        #expect(again.watchesToJudge(at: now).isEmpty)
        #expect(again.dueWatches(at: now + 1_800).isEmpty)
    }

    @Test func restsAfterFailingToJudgeAndWhileOff() throws {
        let (read, id) = try library(["품절", "구매하기"])
        #expect(read.watchesToJudge(at: now).count == 1)
        #expect(read.changingWatch(id, isOn: false).watchesToJudge(at: now).isEmpty)
        let failed = read.failingToJudge(id, reason: "모델 없음", now: now).recordingPage(.success("구매하기"), for: id, now: now)
        #expect(failed.watches[0].problem?.contains("모델 없음") == true)
        #expect(failed.watchesToJudge(at: now + 60).isEmpty)
        #expect(failed.watchesToJudge(at: now + 1_800).count == 1)
    }

    @Test func keepsAnUnseenAlertWhenAnotherArrives() throws {
        let (first, id) = try library(["가", "나"])
        let alerted = try first.settling(#require(first.watches[0].change), as: .match("첫째"), for: id, now: now)
            .recordingPage(.success("다"), for: id, now: now)
        let both = try alerted.settling(#require(alerted.watches[0].change), as: .match("둘째"), for: id, now: now)
        #expect(both.watches[0].alert?.summaries == ["첫째", "둘째"])
        #expect(Announcement(watch: both.watches[0])?.body == "둘째")
    }

    @Test func rereadsOnlyNewContent() throws {
        let watch = try library(["품절"]).0.watches[0]
        #expect(!watch.isNews("품절"))
        #expect(watch.isNews("구매하기"))
        #expect(try !PageWatch(address: "example.com", name: "", condition: "", interval: 60).isNews("처음"))
    }

    @Test func followsTheSameSiteWithOrWithoutWWW() throws {
        let manifest = try PageWatch(address: "example.com", name: "", condition: "", interval: 60).manifest
        #expect(manifest.allowsNavigation(to: URL(string: "https://www.example.com/")))
        #expect(!manifest.allowsNavigation(to: URL(string: "https://www.evil.com/")))
    }

    @Test func survivesSavingAndOpensOlderFiles() throws {
        let (library, _) = try library(["품절", "구매하기"])
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8)).watches.isEmpty)
    }
}
