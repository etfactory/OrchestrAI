import Foundation
import Testing

@testable import OrchestrAICore

struct MacHealthTests {
    private static let gigabyte: Int64 = 1_000_000_000
    private let start = Fixture.date(2027, 1, 2, 9)

    /// 분과 남은 GB, 메모리 부족 여부를 차례로 넣고, 알린 글과 그때의 분을 돌려준다.
    private func warnings(_ steps: [(minute: Int, free: Int64, isShort: Bool)], total: Int64 = 500) -> [String] {
        var history = HealthHistory()
        return steps.flatMap { step in
            let disk = DiskStatus(path: "/", name: "내장", free: step.free * Self.gigabyte, total: total * Self.gigabyte)
            let result = history.observing(
                MacStatus(disks: [disk], isMemoryShort: step.isShort), now: start + Double(step.minute) * 60)
            history = result.history
            return result.warnings.map { "\(step.minute)분 \($0)" }
        }
    }

    @Test func staysQuietWhileNothingIsWrong() {
        #expect(warnings([(0, 120, false), (30, 118, false), (600, 105, false)]).isEmpty)
    }

    @Test func warnsOnceForEachSharpDrop() {
        #expect(warnings([(0, 120, false), (1, 119, false), (60, 99, false), (61, 98, false), (90, 78, false)]) == [
            "60분 내장: 하루 사이 21GB 줄었습니다. 지금 99GB 남았습니다.", "90분 내장: 하루 사이 21GB 줄었습니다. 지금 78GB 남았습니다.",
        ])
    }

    @Test func ignoresASlowDecrease() {
        #expect(warnings((0..<10).map { ($0 * 1_440, Int64(200 - $0 * 15), false) }).isEmpty)
    }

    @Test func remindsOnceADayWhileSpaceIsLowAndAgainAfterRecovery() {
        let text = "내장: 공간이 얼마 남지 않았습니다. 지금 20GB 남았습니다."
        #expect(warnings([(0, 20, false), (60, 20, false), (1_440, 20, false)]) == ["0분 \(text)", "1440분 \(text)"])
        #expect(warnings([(0, 20, false), (10, 30, false), (20, 20, false)]) == ["0분 \(text)", "20분 \(text)"])
        // 기준인 25GB 근처에서 오르내리는 동안에는 다시 알리지 않는다.
        #expect(warnings([(0, 24, false), (10, 26, false), (20, 24, false)]).count == 1)
        #expect(warnings([(0, 16, false)], total: 100).isEmpty)
    }

    @Test func warnsOnlyWhenMemoryStaysShort() {
        func minutes(_ range: ClosedRange<Int>, _ isShort: Bool) -> [(Int, Int64, Bool)] { range.map { ($0, 100, isShort) } }
        #expect(warnings(minutes(0...9, true)).isEmpty)
        #expect(warnings(minutes(0...9, true) + minutes(10...10, false) + minutes(11...19, true)).isEmpty)
        #expect(warnings(minutes(0...30, true)).count == 1)
        // 잠들어 있던 시간은 세지 않는다.
        #expect(warnings([(0, 100, true), (300, 100, true)]).isEmpty)
    }

    @Test func doesNotRepeatTheMemoryWarningAfterTheModelWorks() {
        let short = MacStatus(disks: [], isMemoryShort: true)
        var history = HealthHistory()
        let count = (0...60).reduce(0) { count, minute in
            let result = history.observing(short, judgesMemory: !(20...25).contains(minute), now: start + Double(minute) * 60)
            history = result.history
            return count + result.warnings.count
        }
        #expect(count == 1)
    }

    @Test func survivesSaving() throws {
        let disk = DiskStatus(path: "/", name: "내장", free: 1, total: Self.gigabyte)
        let history = HealthHistory().observing(MacStatus(disks: [disk], isMemoryShort: true), now: start).history
        #expect(try JSONDecoder().decode(HealthHistory.self, from: JSONEncoder().encode(history)) == history)
        #expect(Announcement(health: []) == nil)
    }
}
