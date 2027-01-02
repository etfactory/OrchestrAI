import Foundation

public struct InstalledPlugin: Codable, Equatable, Identifiable, Sendable {
    public struct Failure: Error, Equatable {
        public let reason: String
        public init(reason: String) { self.reason = reason }
    }

    public let manifest: PluginManifest
    public let isOn: Bool
    /// 페이지에서 마지막으로 읽은 글. 화면에만 쓰고 모델에게 주지 않는다.
    public let values: [String: String]?
    public let fetchedAt: Date?
    public let problem: String?
    let triedAt: Date?

    public var id: String { manifest.id }

    fileprivate init(
        manifest: PluginManifest, isOn: Bool = true, values: [String: String]? = nil, fetchedAt: Date? = nil,
        problem: String? = nil, triedAt: Date? = nil
    ) {
        self.manifest = manifest
        self.isOn = isOn
        self.values = values
        self.fetchedAt = fetchedAt
        self.problem = problem
        self.triedAt = triedAt
    }

    fileprivate func switched(on isOn: Bool) -> InstalledPlugin {
        InstalledPlugin(
            manifest: manifest, isOn: isOn, values: values, fetchedAt: fetchedAt, problem: problem, triedAt: triedAt)
    }

    fileprivate func recording(_ result: Result<[String: String], Failure>, now: Date) -> InstalledPlugin {
        switch result {
        case .success(let values):
            InstalledPlugin(manifest: manifest, isOn: isOn, values: values, fetchedAt: now, triedAt: now)
        case .failure(let failure):
            InstalledPlugin(
                manifest: manifest, isOn: isOn, values: values, fetchedAt: fetchedAt, problem: failure.reason, triedAt: now)
        }
    }
}

extension ChatLibrary {
    private static let retryInterval: TimeInterval = 30 * 60

    /// 같은 id의 플러그인은 새것으로 바꾸고, 이전에 읽은 글은 버린다.
    public func installing(_ manifest: PluginManifest) -> ChatLibrary {
        let new = InstalledPlugin(manifest: manifest)
        let isKnown = plugins.contains { $0.id == manifest.id }
        return with(plugins: isKnown ? plugins.map { $0.id == manifest.id ? new : $0 } : plugins + [new])
    }

    public func removingPlugin(_ id: String) -> ChatLibrary { with(plugins: plugins.filter { $0.id != id }) }

    public func switchingPlugin(_ id: String, on isOn: Bool) -> ChatLibrary {
        with(plugins: plugins.map { $0.id == id ? $0.switched(on: isOn) : $0 })
    }

    /// 읽는 동안 플러그인을 바꿨다면 이전 플러그인의 결과는 버린다.
    public func recording(
        _ result: Result<[String: String], InstalledPlugin.Failure>, for manifest: PluginManifest, now: Date
    ) -> ChatLibrary {
        with(plugins: plugins.map { $0.manifest == manifest ? $0.recording(result, now: now) : $0 })
    }

    /// 하루에 한 번, 정한 시각이 지나면 읽는다. 아직 읽은 적이 없으면 바로 읽고, 실패하면 30분 뒤에 다시 시도한다.
    public func pluginsToRefresh(at now: Date, minuteOfDay: Int, calendar: Calendar) -> [InstalledPlugin] {
        let today = calendar.date(atMinute: minuteOfDay, of: now)
        let lastTurn = today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return plugins.filter { plugin in
            guard plugin.isOn else { return false }
            if let fetchedAt = plugin.fetchedAt, fetchedAt >= lastTurn { return false }
            return plugin.triedAt.map { now.timeIntervalSince($0) >= Self.retryInterval || plugin.problem == nil } ?? true
        }
    }
}
