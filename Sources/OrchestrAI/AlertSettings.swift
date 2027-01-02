import Foundation
import Observation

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
    var lastBriefing = defaults.object(forKey: "lastBriefing") as? Date {
        didSet { Self.defaults.set(lastBriefing, forKey: "lastBriefing") }
    }
}
