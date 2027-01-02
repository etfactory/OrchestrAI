import Foundation

public struct DiskStatus: Equatable, Sendable {
    /// 이름이 같은 디스크가 있을 수 있어 위치로 구분한다.
    public let path: String
    public let name: String
    public let free: Int64
    public let total: Int64

    public init(path: String, name: String, free: Int64, total: Int64) {
        self.path = path
        self.name = name
        self.free = free
        self.total = total
    }

    /// 전체의 5%나 15GB보다 적게 남은 상태.
    public var isLow: Bool { free < lowLimit }
    private var lowLimit: Int64 { max(total / 20, HealthHistory.minFree) }
    /// 기준 근처에서 오르내릴 때마다 다시 알리지 않도록, 넉넉히 넘어야 나아진 것으로 본다.
    var hasRecovered: Bool { free >= lowLimit + HealthHistory.recoveryMargin }
    public var text: String { "\(total.gigabytes) 중 \(free.gigabytes) 남음" }
}

public struct MacStatus: Equatable, Sendable {
    public let disks: [DiskStatus]
    /// macOS가 메모리가 부족하다고 알리는 상태.
    public let isMemoryShort: Bool

    public init(disks: [DiskStatus], isMemoryShort: Bool) {
        self.disks = disks
        self.isMemoryShort = isMemoryShort
    }
}

/// 갑자기 나빠졌는지 알기 위해 남겨 두는 최근 기록. 디스크의 이름과 남은 공간 말고는 담지 않는다.
public struct HealthHistory: Codable, Equatable, Sendable {
    private struct Sample: Codable, Equatable {
        let date: Date
        let free: Int64
    }

    static let minFree: Int64 = 15_000_000_000
    static let recoveryMargin: Int64 = 2_000_000_000
    static let sharpDrop: Int64 = 20_000_000_000
    private static let day: TimeInterval = 24 * 60 * 60
    private static let sampleInterval: TimeInterval = 30 * 60
    private static let shortMemoryPeriod: TimeInterval = 10 * 60
    /// 이보다 오래 확인하지 못했으면 Mac이 잠들어 있던 것으로 본다.
    private static let maxGap: TimeInterval = 5 * 60
    private static let memoryKey = "memory"

    private var samples: [String: [Sample]] = [:]
    /// 마지막으로 알린 때. 나아지면 지워서, 다시 나빠질 때 또 알린다.
    private var warned: [String: Date] = [:]
    private var memoryShortSince: Date?
    private var checkedAt: Date?

    public init() {}

    /// 지금 상태를 더한 기록과, 새로 알릴 것. 모델을 쓰는 동안처럼 메모리를 판단할 수 없으면 `judgesMemory`를 끈다.
    public func observing(_ status: MacStatus, judgesMemory: Bool = true, now: Date) -> (history: HealthHistory, warnings: [String]) {
        var next = self
        let disks = status.disks.compactMap { next.observe($0, now: now) }
        let memory = next.observeMemory(isShort: judgesMemory ? status.isMemoryShort : nil, now: now)
        next.checkedAt = now
        return (next, disks + [memory].compactMap(\.self))
    }

    private mutating func observe(_ disk: DiskStatus, now: Date) -> String? {
        let recent = (samples[disk.path] ?? []).filter { now.timeIntervalSince($0.date) < Self.day }
        let drop = (recent.map(\.free).max() ?? disk.free) - disk.free
        let isDue = recent.last.map { now.timeIntervalSince($0.date) >= Self.sampleInterval } ?? true
        samples[disk.path] = recent + (isDue ? [Sample(date: now, free: disk.free)] : [])

        if disk.hasRecovered { warned[disk.path] = nil }
        let isLowNews = disk.isLow && shouldWarn(disk.path, now: now)
        guard drop >= Self.sharpDrop || isLowNews else { return nil }
        // 한 번 알린 만큼은 다시 세지 않는다.
        samples[disk.path] = [Sample(date: now, free: disk.free)]
        let change = drop >= Self.sharpDrop ? "하루 사이 \(drop.gigabytes) 줄었습니다. " : ""
        return "\(disk.name): \(change)\(disk.isLow ? "공간이 얼마 남지 않았습니다. " : "")지금 \(disk.free.gigabytes) 남았습니다."
    }

    private mutating func observeMemory(isShort: Bool?, now: Date) -> String? {
        let wasAsleep = checkedAt.map { now.timeIntervalSince($0) > Self.maxGap } ?? true
        memoryShortSince = isShort == true ? (wasAsleep ? now : memoryShortSince ?? now) : nil
        let isLasting = memoryShortSince.map { now.timeIntervalSince($0) >= Self.shortMemoryPeriod } ?? false
        if isShort == false { warned[Self.memoryKey] = nil }
        guard isLasting, shouldWarn(Self.memoryKey, now: now) else { return nil }
        return "메모리가 10분 넘게 부족합니다. 쓰지 않는 앱을 닫아 보세요."
    }

    /// 나쁜 상태가 이어지면 하루에 한 번만 알린다.
    private mutating func shouldWarn(_ key: String, now: Date) -> Bool {
        if let last = warned[key], now.timeIntervalSince(last) < Self.day { return false }
        warned[key] = now
        return true
    }
}

extension Announcement {
    /// 알릴 것이 없으면 nil.
    public init?(health warnings: [String]) {
        guard !warnings.isEmpty else { return nil }
        self.init(title: "Mac 상태를 확인해 주세요", body: warnings.joined(separator: "\n"))
    }
}

private extension Int64 {
    /// 디스크 용량은 macOS처럼 1,000을 단위로 센다.
    var gigabytes: String { "\(self / 1_000_000_000)GB" }
}
