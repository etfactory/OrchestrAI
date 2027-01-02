import Foundation
import Observation
import OrchestrAICore

/// 사용자가 받기로 한 알림과 자동으로 일할 시각. 알림은 직접 켜기 전에는 모두 꺼져 있다.
@MainActor
@Observable
final class AlertSettings {
    private static let defaultMinute = 8 * 60
    private static let defaultPluginMinute = 5 * 60
    private static let defaults = UserDefaults.standard

    var alertsUrgentMail = defaults.bool(forKey: "alertsUrgentMail") {
        didSet { Self.defaults.set(alertsUrgentMail, forKey: "alertsUrgentMail") }
    }
    var showsBriefing = defaults.bool(forKey: "showsBriefing") {
        didSet { Self.defaults.set(showsBriefing, forKey: "showsBriefing") }
    }
    var tracksPromises = defaults.bool(forKey: "tracksPromises") {
        didSet { Self.defaults.set(tracksPromises, forKey: "tracksPromises") }
    }
    var tidiesFiles = defaults.bool(forKey: "tidiesFiles") {
        didSet { Self.defaults.set(tidiesFiles, forKey: "tidiesFiles") }
    }
    /// 자정부터 센 분.
    var briefingMinute = defaults.object(forKey: "briefingMinute") as? Int ?? defaultMinute {
        didSet { Self.defaults.set(briefingMinute, forKey: "briefingMinute") }
    }
    /// 플러그인의 페이지를 읽을 시각. 자정부터 센 분.
    var pluginMinute = defaults.object(forKey: "pluginMinute") as? Int ?? defaultPluginMinute {
        didSet { Self.defaults.set(pluginMinute, forKey: "pluginMinute") }
    }
    /// 날씨를 볼 지역. 고르지 않으면 날씨 서비스에 연결하지 않는다.
    var region = defaults.data(forKey: "weatherPlace").flatMap({ try? JSONDecoder().decode(Region.self, from: $0) }) {
        didSet { Self.defaults.set(region.flatMap { try? JSONEncoder().encode($0) }, forKey: "weatherPlace") }
    }
    var newsSources = (defaults.stringArray(forKey: "newsSources") ?? []).compactMap(NewsSource.init) {
        didSet { Self.defaults.set(newsSources.map(\.rawValue), forKey: "newsSources") }
    }
    var watchesMac = defaults.bool(forKey: "watchesMac") {
        didSet { Self.defaults.set(watchesMac, forKey: "watchesMac") }
    }
    var healthHistory = defaults.data(forKey: "healthHistory")
        .flatMap({ try? JSONDecoder().decode(HealthHistory.self, from: $0) }) ?? HealthHistory() {
        didSet { Self.defaults.set(try? JSONEncoder().encode(healthHistory), forKey: "healthHistory") }
    }
    var watchesDocker = defaults.bool(forKey: "watchesDocker") {
        didSet { Self.defaults.set(watchesDocker, forKey: "watchesDocker") }
    }
    var makesReports = defaults.bool(forKey: "makesReports") {
        didSet { Self.defaults.set(makesReports, forKey: "makesReports") }
    }
    /// 마지막으로 저절로 리포트를 만든 때.
    var lastReport = defaults.object(forKey: "lastReport") as? Date {
        didSet { Self.defaults.set(lastReport, forKey: "lastReport") }
    }
    var lastBriefing = defaults.object(forKey: "lastBriefing") as? Date {
        didSet { Self.defaults.set(lastBriefing, forKey: "lastBriefing") }
    }
}
