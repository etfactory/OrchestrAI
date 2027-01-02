import OrchestrAICore
import SwiftUI

/// 컨테이너의 상태와 찾은 문제를 보는 화면.
struct DockerView: View {
    let model: AppModel
    /// 화면을 열 때의 순서. 새 문제는 아래에 더해, 누르려던 카드가 밀리지 않게 한다.
    @State private var shownIDs: [UUID] = []

    private var visible: [ContainerAlert] { model.library.visibleContainerAlerts }
    private var shown: [ContainerAlert] {
        shownIDs.compactMap { id in visible.first { $0.id == id } } + visible.filter { !shownIDs.contains($0.id) }.reversed()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Docker").font(.title2.weight(.semibold))
                    Spacer()
                    if let status = model.dockerStatus { Text(status).font(.caption).foregroundStyle(Theme.accent) }
                    if model.alerts.watchesDocker {
                        Button(model.isCheckingDocker ? "확인하는 중…" : "지금 확인") { Task { await model.checkDocker() } }
                            .disabled(model.isCheckingDocker)
                    }
                }
                settings
                ForEach(shown) { ContainerAlertCard(model: model, alert: $0) }
                if model.alerts.watchesDocker { containers }
            }
            .pageLayout()
        }
        .onAppear { shownIDs = visible.map(\.id) }
        // 화면을 나갈 때 본 것으로 적어, 보는 동안에는 새 문제 표시가 남아 있게 한다.
        .onDisappear { if !model.library.unseenContainerAlerts.isEmpty { model.commit(model.library.seeingContainerAlerts()) } }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(title: "컨테이너 지켜보기", isOn: Binding(
                get: { model.alerts.watchesDocker }, set: { isOn in Task { await model.setDockerWatching(isOn) } }))
            Text("5분마다 상태와 새 로그를 읽어, 갑자기 꺼지거나 계속 다시 시작하거나 새 오류가 생기면 원인을 정리해 알립니다. 읽기만 하고 컨테이너를 켜거나 끄거나 지우지 않습니다. 로그는 이 Mac 밖으로 나가지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private var containers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("컨테이너").font(.headline)
            if let problem = model.dockerProblem {
                Text(problem).foregroundStyle(.secondary)
            }
            if model.containers.isEmpty, model.dockerProblem == nil {
                Text(model.isCheckingDocker ? "확인하는 중…" : "컨테이너가 없습니다").foregroundStyle(.secondary)
            }
            ForEach(model.containers) { container in
                HStack {
                    Text(container.name).lineLimit(1)
                    Text(container.image).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(container.stateText).foregroundStyle(container.isHealthy ? Color.secondary : .red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct ContainerAlertCard: View {
    let model: AppModel
    let alert: ContainerAlert
    @State private var showsLog = false
    @State private var isDeleting = false

    /// 켜 두지 않으면 살펴보지 않는다.
    private var isWaiting: Bool { !alert.isSettled && model.alerts.watchesDocker }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(alert.container): \(alert.title)").font(.headline)
                if !alert.isSeen { Text("새 문제").font(.caption.bold()).foregroundStyle(Theme.accent) }
                Spacer()
                Button("삭제", role: .destructive) { isDeleting = true }
            }
            Text(alert.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            if let diagnosis = alert.diagnosis {
                Text("짐작되는 원인: \(diagnosis.cause)").textSelection(.enabled)
                if let check = diagnosis.check { Text("확인할 것: \(check)").textSelection(.enabled) }
            } else {
                Text(isWaiting ? "원인을 살펴보려고 합니다…" : "원인을 정리하지 못했습니다. 로그를 확인해 주세요.").foregroundStyle(.secondary)
                if let failure = alert.failure { Text(failure).font(.caption).foregroundStyle(.secondary) }
            }
            if !alert.lines.isEmpty {
                DisclosureGroup("로그 보기", isExpanded: $showsLog) {
                    Text(alert.lines.joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        // 위 카드의 설명이 늘어나며 자리가 바뀔 수 있어, 무엇을 지우는지 확인한다.
        .confirmationDialog("이 문제를 삭제할까요?", isPresented: $isDeleting) {
            Button("삭제", role: .destructive) { model.commit(model.library.removingContainerAlert(alert.id)) }
        } message: {
            Text("\(alert.container): \(alert.title)")
        }
    }
}
