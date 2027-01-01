import OrchestrAICore
import SwiftUI

/// 사용자를 기다리는 모든 것. 추가할 일정과 처리할 메일이 모인다.
struct InboxView: View {
    private static let maxWidth: CGFloat = 680
    @Bindable var model: AppModel
    /// 메뉴 막대 창에는 메일만 들어갈 자리가 있다. 설정은 메인 창에 둔다.
    var isCompact = false
    /// 결정한 메일은 화면을 다시 열 때까지 제자리에 둔다. 그러지 않으면 다음 카드가
    /// 포인터 밑으로 올라와, 두 번 눌렀을 때 엉뚱한 일정을 추가할 수 있다.
    @State private var shownIDs: [String] = []
    @State private var showsRest = false

    private var waitingIDs: [String] { model.waitingMail.map(\.id) }
    /// 카드가 나타난 순서. 새 카드는 언제나 맨 아래에 붙는다.
    private var shown: [InboxItem] { shownIDs.compactMap { id in model.library.inbox.first { $0.id == id } } }
    private var rest: [InboxItem] { model.library.inbox.filter { !shownIDs.contains($0.id) }.reversed() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if shown.isEmpty {
                    Text("확인할 메일이 없습니다.").foregroundStyle(.secondary)
                }
                ForEach(shown) { InboxCard(model: model, item: $0) }
                if !rest.isEmpty { restSection }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(isCompact ? 14 : 24)
        }
        .onAppear { shownIDs = waitingIDs }
        .onChange(of: waitingIDs) { shownIDs += waitingIDs.filter { !shownIDs.contains($0) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("승인함").font(isCompact ? .headline : .title2.weight(.semibold))
                Spacer()
                if model.mailTask != nil {
                    Button("중지", action: model.stopMail)
                } else {
                    Button("지금 확인", action: model.processMailNow).disabled(model.activity != nil)
                }
            }
            if !isCompact {
                Toggle("새 메일 자동 처리", isOn: $model.isAutomatic).toggleStyle(.switch)
                Text("전원이 연결되어 있고 Mail이 열려 있으면, Mac을 2분 넘게 쓰지 않을 때 새 메일을 정리합니다.")
                    .font(.caption).foregroundStyle(.secondary)
                AlertControls(model: model)
            }
            if let problem = model.mailProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
            } else if let status = model.mailStatus {
                ActivityRow(status: status)
            } else if let last = model.lastMailCheck {
                Text("마지막 확인: \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var restSection: some View {
        Button { showsRest.toggle() } label: {
            Label("그 밖의 메일 \(rest.count)통", systemImage: showsRest ? "chevron.down" : "chevron.right")
        }
        .buttonStyle(HitAreaButtonStyle())
        .foregroundStyle(.secondary)
        if showsRest { ForEach(rest) { DigestRow(item: $0.mail).opacity(0.7) } }
    }
}

private struct AlertControls: View {
    let model: AppModel
    private var alerts: AlertSettings { model.alerts }

    /// 시각 선택기는 날짜로, 설정은 자정부터 센 분으로 다룬다.
    private var time: Binding<Date> {
        let calendar = model.calendar
        return Binding(
            get: {
                calendar.date(
                    bySettingHour: alerts.briefingMinute / 60, minute: alerts.briefingMinute % 60, second: 0, of: .now) ?? .now
            },
            set: { model.setBriefingMinute(calendar.minuteOfDay(of: $0)) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("중요한 메일 알림", isOn: Binding(
                get: { alerts.alertsUrgentMail }, set: { isOn in Task { await model.setUrgentAlerts(isOn) } }))
                .disabled(!model.isAutomatic)
                .help("자동 처리 중에 급한 메일을 찾으면 알립니다")
            HStack {
                Toggle("아침 브리핑", isOn: Binding(
                    get: { alerts.showsBriefing }, set: { isOn in Task { await model.setBriefing(isOn) } }))
                    .help("정한 시각이 지나고 Mac을 쓰기 시작하면 한 번 알립니다")
                DatePicker("브리핑 시각", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Button("미리 보기") { Task { await model.previewBriefing() } }
            }
        }
        .toggleStyle(.switch)
    }
}

private struct InboxCard: View {
    let model: AppModel
    let item: InboxItem

    /// 아직 결정하지 않은 일정이나 방금 결정한 일정.
    private var event: EventProposal? {
        item.openEvent(at: .now, calendar: model.calendar) ?? item.mail.event.flatMap { $0.status == .pending ? nil : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DigestRow(item: item.mail)
            if let event {
                EventView(model: model, location: EventLocation(inboxMailID: item.id), event: event, keepsHeight: true)
            }
            if item.isDone {
                Label("확인했습니다", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            } else if event == nil {
                Button("확인했어요") { model.finishMail(item.id) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
