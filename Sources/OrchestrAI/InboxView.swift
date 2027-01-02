import OrchestrAICore
import SwiftUI

/// 사용자를 기다리는 모든 것. 추가할 일정과 처리할 메일이 모인다.
struct InboxView: View {
    private static let maxWidth: CGFloat = 680
    @Bindable var model: AppModel
    /// 메뉴 막대 창에는 메일만 들어갈 자리가 있다. 설정은 메인 창에 둔다.
    var isCompact = false
    /// 작은 창에서 오늘 화면으로 갈 때 쓴다. 메인 창에서는 할 일이 없다.
    var openMainWindow: () -> Void = {}
    /// 결정한 메일은 화면을 다시 열 때까지 제자리에 둔다. 그러지 않으면 다음 카드가
    /// 포인터 밑으로 올라와, 두 번 눌렀을 때 엉뚱한 일정을 추가할 수 있다.
    @State private var shownIDs: [String] = []
    /// 카드가 나타날 때의 발신자 중요도. 결정하는 도중에 안내 줄이 생기거나 사라져 카드가 밀리지 않게 한다.
    @State private var standings: [String: SenderStanding] = [:]
    /// 화면을 열 때 있던 약속은 메일 위에, 그 뒤에 찾은 약속은 메일 아래에 둔다. 카드가 밀리지 않게 하기 위해서다.
    @State private var knownPromiseIDs: [String] = []
    @State private var newPromiseIDs: [String] = []
    /// 페이지 변화도 약속과 같은 이유로 나누어 둔다.
    @State private var knownWatchIDs: [UUID] = []
    @State private var newWatchIDs: [UUID] = []
    @State private var showsRest = false

    private var waitingIDs: [String] { model.waitingMail.map(\.id) }
    /// 카드가 나타난 순서. 새 카드는 언제나 맨 아래에 붙는다.
    private var shown: [InboxItem] { shownIDs.compactMap { id in model.library.inbox.first { $0.id == id } } }
    private var rest: [InboxItem] { model.library.inbox.filter { !shownIDs.contains($0.id) }.reversed() }

    private var unseenWatchIDs: [UUID] { model.library.unseenWatches.map(\.id) }
    private var openPromiseIDs: [String] { model.library.openPromises.map(\.id) }
    private var unreadSentCount: Int { model.library.unreadSentCount + model.skippedSentCount }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                BriefingCard(model: model) {
                    model.selection = .today
                    openMainWindow()
                }
                ForEach(model.activePlugins) { PluginCard(model: model, plugin: $0) }
                watchSection(knownWatchIDs)
                promiseSection(knownPromiseIDs, title: "내가 한 약속")
                if shown.isEmpty {
                    Text("확인할 메일이 없습니다.").foregroundStyle(.secondary)
                }
                ForEach(shown) { InboxCard(model: model, item: $0, standing: standings[$0.id]) }
                // 메일을 정리하는 동안은 위쪽 카드가 늘어나 이 자리가 밀리므로 누르지 못하게 한다.
                promiseSection(newPromiseIDs, title: "새로 찾은 약속").disabled(model.mailTask != nil)
                watchSection(newWatchIDs).disabled(model.mailTask != nil)
                if !rest.isEmpty { restSection }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(isCompact ? 14 : 24)
        }
        .onAppear {
            shownIDs = []
            standings = [:]
            showNewMail()
            knownPromiseIDs = openPromiseIDs
            newPromiseIDs = []
            knownWatchIDs = unseenWatchIDs
            newWatchIDs = []
        }
        .onChange(of: unseenWatchIDs) {
            newWatchIDs += unseenWatchIDs.filter { !(knownWatchIDs + newWatchIDs).contains($0) }
        }
        .onChange(of: openPromiseIDs) {
            newPromiseIDs += openPromiseIDs.filter { !(knownPromiseIDs + newPromiseIDs).contains($0) }
        }
        .onChange(of: waitingIDs) { showNewMail() }
    }

    private func showNewMail() {
        let new = model.waitingMail.filter { !shownIDs.contains($0.id) }
        shownIDs += new.map(\.id)
        standings.merge(new.compactMap { item in
            model.library.standing(of: item.mail.sender, at: .now).map { (item.id, $0) }
        }) { _, new in new }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("승인함").font(isCompact ? .headline : .title2.weight(.semibold))
                Spacer()
                if model.mailTask != nil {
                    Button("중지", action: model.stopMail)
                } else {
                    Button("지금 확인", action: model.processMailNow)
                        .disabled(model.isModelBusy)
                }
            }
            if !isCompact {
                SettingRow(title: "새 메일 자동 처리", isOn: $model.isAutomatic)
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
            if model.alerts.tracksPromises, unreadSentCount > 0 {
                Text("보낸 메일 \(unreadSentCount)통은 약속이 있는지 읽지 못했습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func watchSection(_ ids: [UUID]) -> some View {
        let watches = ids.compactMap { id in model.library.watches.first { $0.id == id } }
        if !watches.isEmpty {
            Text("바뀐 페이지").font(.headline).foregroundStyle(.secondary)
            ForEach(watches) { WatchAlertCard(model: model, watch: $0) }
        }
    }

    @ViewBuilder private func promiseSection(_ ids: [String], title: String) -> some View {
        let promises = ids.compactMap { id in model.library.promises.first { $0.id == id } }
        if model.alerts.tracksPromises, !promises.isEmpty {
            Text(title).font(.headline).foregroundStyle(.secondary)
            ForEach(promises) { PromiseCard(model: model, promise: $0) }
        }
    }

    @ViewBuilder private var restSection: some View {
        Button { showsRest.toggle() } label: {
            Label("그 밖의 메일 \(rest.count)통", systemImage: showsRest ? "chevron.down" : "chevron.right")
        }
        .buttonStyle(HitAreaButtonStyle())
        .foregroundStyle(.secondary)
        if showsRest {
            ForEach(rest) { item in
                // 처리한 메일이라도 쓰던 답장이 있으면 이어서 쓸 수 있게 한다.
                if model.replies[item.id] != nil {
                    InboxCard(model: model, item: item, standing: nil)
                } else {
                    DigestRow(item: item.mail).opacity(0.7)
                }
            }
        }
    }
}

private struct AlertControls: View {
    let model: AppModel
    private var alerts: AlertSettings { model.alerts }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(title: "중요한 메일 알림", isOn: binding(\.alertsUrgentMail, model.setUrgentAlerts))
                .disabled(!model.isAutomatic)
                .help("자동 처리 중에 급한 메일을 찾으면 알립니다")
            SettingRow(title: "보낸 메일의 약속 추적", isOn: binding(\.tracksPromises, model.setTracksPromises))
                .help("메일을 정리할 때 최근 3일 동안 보낸 메일도 읽고, 하겠다고 한 일을 기한 전에 알립니다")
            BriefingSetting(model: model)
        }
    }

    /// 켤 때 알림 권한을 물을 수 있어서, 값을 바로 바꾸지 않고 모델에 맡긴다.
    private func binding(
        _ setting: KeyPath<AlertSettings, Bool>, _ change: @escaping @MainActor (Bool) async -> Void
    ) -> Binding<Bool> {
        Binding(get: { alerts[keyPath: setting] }, set: { isOn in Task { await change(isOn) } })
    }
}

/// 승인함과 오늘 화면에서 함께 쓴다.
struct BriefingSetting: View {
    let model: AppModel

    var body: some View {
        SettingRow(title: "아침 브리핑", isOn: Binding(
            get: { model.alerts.showsBriefing }, set: { isOn in Task { await model.setBriefing(isOn) } })
        ) {
            Button("미리 보기") { Task { await model.previewBriefing() } }
            MinutePicker(title: "브리핑 시각", calendar: model.calendar, minute: Binding(
                get: { model.alerts.briefingMinute }, set: { model.setBriefingMinute($0) }))
        }
        .help("정한 시각이 지나고 Mac을 쓰기 시작하면 한 번 알립니다")
    }
}

/// 이름은 왼쪽 끝, 토글은 오른쪽 끝에 두는 설정 한 줄. 딸린 설정은 토글 바로 왼쪽에 온다.
struct SettingRow<Extra: View>: View {
    let title: String
    @Binding var isOn: Bool
    @ViewBuilder var extra: Extra

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer()
            extra
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
    }
}

extension SettingRow where Extra == EmptyView {
    init(title: String, isOn: Binding<Bool>) {
        self.init(title: title, isOn: isOn) {}
    }
}

private struct InboxCard: View {
    let model: AppModel
    let item: InboxItem
    let standing: SenderStanding?

    private var location: EventLocation { EventLocation(inboxMailID: item.id) }
    private var reply: ReplyDraft? { model.replies[item.id] }
    /// 아직 결정하지 않은 일정이나 방금 결정한 일정.
    private var event: EventProposal? {
        item.openEvent(at: .now, calendar: model.calendar) ?? item.mail.event.flatMap { $0.status == .pending ? nil : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DigestRow(item: item.mail)
            if let standing { standingRow(standing) }
            if let event {
                EventView(model: model, location: location, event: event, keepsHeight: true)
            }
            if item.isDone {
                Label(
                    model.library.isIgnored(item.mail) ? "중요하지 않다고 기억했습니다" : "확인했습니다",
                    systemImage: "checkmark.circle.fill"
                ).foregroundStyle(.secondary)
            }
            HStack {
                if !item.isDone, event == nil { Button("확인했어요") { model.finishMail(item.id) } }
                Button(reply?.isOpen == true ? "답장 접기" : "답장 초안") { model.toggleReply(to: item.id) }
                if !item.isDecided {
                    Spacer()
                    Button("중요하지 않아요") { model.ignoreMail(item.mail) }
                        .disabled(model.isSaving(location))
                        .help("같은 발신자에게 두 번 누르면 그 발신자의 메일을 아래로 보내고 급한 메일 알림에서 뺍니다")
                }
            }
            if let reply, reply.isOpen { ReplyView(model: model, item: item.mail, reply: reply) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// 순서를 바꾼 이유를 보여 주고 되돌릴 수 있게 한다.
    private func standingRow(_ standing: SenderStanding) -> some View {
        let isForgotten = model.library.standing(of: item.mail.sender, at: model.clock) == nil
        return HStack(spacing: 6) {
            Label(
                isForgotten ? "기억을 지웠습니다" : standing == .preferred ? "자주 처리한 발신자" : "중요하지 않다고 한 발신자",
                systemImage: standing == .preferred ? "arrow.up" : "arrow.down")
            // 줄 높이가 바뀌지 않도록 없애지 않고 숨긴다.
            Button("기억 지우기") { model.forgetSender(item.mail.sender) }
                .buttonStyle(.link)
                .opacity(isForgotten ? 0 : 1)
                .disabled(isForgotten)
        }
        .lineLimit(1)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
