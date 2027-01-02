import SwiftUI

/// 사이드바와 입력창에 무엇을 둘지 고르는 화면.
struct SettingsView: View {
    let model: AppModel

    private var display: DisplaySettings { model.display }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("설정").font(.title2.weight(.semibold))
                section("사이드바 메뉴", note: "메뉴에서 빼도 켜 둔 자동 처리와 알림은 계속됩니다. 멈추려면 그 기능의 화면에서 꺼 주세요.") {
                    ForEach(Feature.allCases) { feature in
                        row(feature.title, feature.systemImage, isOn: Binding(
                            get: { display.shows(feature) }, set: { display.setShows($0, feature) }))
                    }
                }
                section("채팅 창의 바로 시작 버튼", note: "메뉴 막대의 작은 창에도 똑같이 적용됩니다. 플러그인을 추가하고 켜면 여기에도 나옵니다.") {
                    ForEach(model.quickActions) { action in
                        row(action.title, action.systemImage, isOn: Binding(
                            get: { display.shows(action) }, set: { display.setShows($0, action) }))
                    }
                }
            }
            .pageLayout()
        }
    }

    private func section(_ title: String, note: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            rows()
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ title: String, _ systemImage: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
            SettingRow(title: title, isOn: isOn)
        }
    }
}
