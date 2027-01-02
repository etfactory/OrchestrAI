import Foundation
import Observation
import OrchestrAICore

/// 사이드바에서 여는 기능.
enum Feature: String, CaseIterable, Identifiable {
    case today, inbox, files, documents, watches, reports, docker, plugins

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "오늘"
        case .inbox: "승인함"
        case .files: "파일 정리"
        case .documents: "문서"
        case .watches: "페이지 지켜보기"
        case .reports: "작업 리포트"
        case .docker: "Docker"
        case .plugins: "플러그인"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "sun.max"
        case .inbox: "tray"
        case .files: "folder.badge.gearshape"
        case .documents: "doc.text.magnifyingglass"
        case .watches: "eye"
        case .reports: "chart.bar.doc.horizontal"
        case .docker: "shippingbox"
        case .plugins: "puzzlepiece.extension"
        }
    }
}

/// 입력창 아래의 바로 시작 버튼.
enum QuickAction: Identifiable {
    case mail, file
    case plugin(InstalledPlugin)

    var id: String {
        switch self {
        case .mail: "mail"
        case .file: "file"
        case .plugin(let plugin): "plugin-\(plugin.id)"
        }
    }

    var title: String {
        switch self {
        case .mail: "메일 정리"
        case .file: "파일"
        case .plugin(let plugin): plugin.manifest.name
        }
    }

    var systemImage: String {
        switch self {
        case .mail: "envelope"
        case .file: "paperclip"
        case .plugin: Feature.plugins.systemImage
        }
    }
}

/// 사용자가 화면에서 뺀 것. 나중에 생긴 기능이 저절로 보이도록, 고른 것이 아니라 뺀 것을 적어 둔다.
@MainActor
@Observable
final class DisplaySettings {
    private static let defaults = UserDefaults.standard

    private var hiddenFeatures = Set(defaults.stringArray(forKey: "hiddenFeatures") ?? []) {
        didSet { Self.defaults.set(hiddenFeatures.sorted(), forKey: "hiddenFeatures") }
    }
    private var hiddenQuickActions = Set(defaults.stringArray(forKey: "hiddenQuickActions") ?? []) {
        didSet { Self.defaults.set(hiddenQuickActions.sorted(), forKey: "hiddenQuickActions") }
    }

    func shows(_ feature: Feature) -> Bool { !hiddenFeatures.contains(feature.rawValue) }
    func shows(_ action: QuickAction) -> Bool { !hiddenQuickActions.contains(action.id) }

    func setShows(_ isShown: Bool, _ feature: Feature) {
        hiddenFeatures = isShown ? hiddenFeatures.subtracting([feature.rawValue]) : hiddenFeatures.union([feature.rawValue])
    }

    func setShows(_ isShown: Bool, _ action: QuickAction) {
        hiddenQuickActions = isShown ? hiddenQuickActions.subtracting([action.id]) : hiddenQuickActions.union([action.id])
    }
}

extension AppModel {
    /// 입력창에 둘 수 있는 버튼 모두. 꺼 둔 플러그인은 실행할 수 없어 빠진다.
    var quickActions: [QuickAction] { [.mail, .file] + activePlugins.map(QuickAction.plugin) }
}
