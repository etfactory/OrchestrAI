import OrchestrAICore
import SwiftUI

/// 오늘 화면에 보이는 디스크와 메모리 상태.
struct HealthCard: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mac 상태").font(.headline)
            if let status = model.macStatus {
                ForEach(status.disks, id: \.path) { disk in
                    row(disk.name, disk.text, systemImage: "internaldrive", isBad: disk.isLow)
                }
                row("메모리", status.isMemoryShort ? "부족함" : "여유 있음", systemImage: "memorychip", isBad: status.isMemoryShort)
            }
            SettingRow(title: "나빠지면 알리기", isOn: Binding(
                get: { model.alerts.watchesMac }, set: { isOn in Task { await model.setHealthAlerts(isOn) } }))
            Text("디스크가 얼마 남지 않았거나 하루 사이 20GB 넘게 줄었을 때, 메모리가 10분 넘게 부족할 때 알립니다. 파일이나 앱은 건드리지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func row(_ name: String, _ text: String, systemImage: String, isBad: Bool) -> some View {
        HStack {
            Image(systemName: systemImage).frame(width: 22).accessibilityHidden(true)
            Text(name).lineLimit(1)
            Spacer()
            Text(text).foregroundStyle(isBad ? Color.red : .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
