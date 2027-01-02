import AppKit
import OrchestrAICore
import SwiftUI

/// 지켜볼 페이지를 추가하고 관리하는 화면.
struct WatchesView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel
    @State private var address = ""
    @State private var name = ""
    @State private var condition = ""
    @State private var interval = PageWatch.defaultInterval

    private var isFull: Bool { model.library.watches.count >= ChatLibrary.maxWatches }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("페이지 지켜보기").font(.title2.weight(.semibold))
                Text("페이지를 정한 간격으로 확인하고, 기다리던 변화가 있을 때만 알립니다. 로그인해야 보이는 페이지는 확인할 수 없고, Mac이 잠들어 있으면 깨어난 뒤에 확인합니다.")
                    .font(.caption).foregroundStyle(.secondary)
                form
                if model.library.watches.isEmpty { Text("지켜보는 페이지가 없습니다.").foregroundStyle(.secondary) }
                ForEach(model.library.watches) { WatchRow(model: model, watch: $0) }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("페이지 주소", text: $address, prompt: Text("https://… 브라우저의 주소를 붙여 넣으세요"))
            TextField("기다리는 것", text: $condition, prompt: Text("예: 재입고되면 (비워 두면 의미 있는 변화는 모두 알립니다)"))
            HStack {
                TextField("이름", text: $name, prompt: Text("이름 (선택)"))
                IntervalPicker(interval: $interval)
                Button("추가", action: add).disabled(address.nonBlank == nil || isFull)
            }
            if isFull { Text("\(ChatLibrary.maxWatches)개까지 지켜볼 수 있습니다.").font(.caption).foregroundStyle(.red) }
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit(add)
        .card()
    }

    private func add() {
        guard address.nonBlank != nil, !isFull,
            model.addWatch(address: address, name: name, condition: condition, interval: interval)
        else { return }
        (address, name, condition) = ("", "", "")
    }
}

private struct IntervalPicker: View {
    @Binding var interval: Int

    var body: some View {
        Picker("확인 간격", selection: $interval) {
            ForEach(PageWatch.intervals, id: \.self) { Text(Self.title($0)).tag($0) }
        }
        .labelsHidden().fixedSize()
    }

    private static func title(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)분마다" : minutes < 1_440 ? "\(minutes / 60)시간마다" : "하루에 한 번"
    }
}

private struct WatchRow: View {
    let model: AppModel
    let watch: PageWatch

    private var isChecking: Bool { model.checkingWatches.contains(watch.id) }
    private var status: String {
        if isChecking { return "확인하는 중…" }
        if let problem = watch.problem { return problem }
        guard let checkedAt = watch.checkedAt else { return "아직 확인하지 않았습니다" }
        let time = checkedAt.formatted(date: .abbreviated, time: .shortened)
        return watch.hasChange ? "\(time)에 바뀐 내용을 찾았습니다. 모델이 다른 일을 하거나 Mac이 저전력 모드이면 조금 뒤에 살펴봅니다" : "\(time)에 확인"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(watch.name).font(.headline)
                    Text(watch.condition.nonBlank.map { "기다리는 것: \($0)" } ?? "의미 있는 변화는 모두 알림")
                    Text("연결하는 곳: \(watch.manifest.host)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(watch.name, isOn: Binding(get: { watch.isOn }, set: { model.changeWatch(watch.id, isOn: $0) }))
                    .toggleStyle(.switch).labelsHidden()
            }
            if let alert = watch.alert { WatchAlertText(alert: alert) }
            Text(status).font(.caption).foregroundStyle(watch.problem == nil || isChecking ? Color.secondary : .red)
            HStack {
                Button("지금 확인") { model.checkWatch(watch) }.disabled(isChecking || !watch.isOn)
                Button("페이지 열기") { NSWorkspace.shared.open(watch.manifest.url) }
                IntervalPicker(interval: Binding(get: { watch.interval }, set: { model.changeWatch(watch.id, interval: $0) }))
                Spacer()
                Button("삭제", role: .destructive) { model.removeWatch(watch.id) }
            }
        }
        .card()
    }
}

private struct WatchAlertText: View {
    let alert: PageWatch.Alert

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(alert.summaries.joined(separator: "\n")).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text("\(alert.date.formatted(date: .abbreviated, time: .shortened))에 바뀜").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// 승인함에 보이는 페이지 변화.
struct WatchAlertCard: View {
    let model: AppModel
    let watch: PageWatch

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(watch.name).font(.headline)
            if let alert = watch.alert { WatchAlertText(alert: alert) }
            HStack {
                Button("페이지 열기") {
                    NSWorkspace.shared.open(watch.manifest.url)
                    model.seeWatchAlert(watch.id)
                }
                if watch.unseenAlert != nil {
                    Button("확인했어요") { model.seeWatchAlert(watch.id) }
                } else {
                    Label("확인했습니다", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
