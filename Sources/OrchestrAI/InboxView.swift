import OrchestrAICore
import SwiftUI

/// Everything that waits for the user: events to add and mail to act on.
struct InboxView: View {
    private static let maxWidth: CGFloat = 680
    @Bindable var model: AppModel
    /// Decided mail stays in place until the view is opened again. Otherwise the next card would slide
    /// under the pointer, and a double click could add the wrong event.
    @State private var shownIDs: [String] = []
    @State private var showsRest = false

    private var waitingIDs: [String] { model.waitingMail.map(\.id) }
    /// In the order the cards appeared, so that a new one is always added below the others.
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
            .padding(24)
        }
        .onAppear { shownIDs = waitingIDs }
        .onChange(of: waitingIDs) { shownIDs += waitingIDs.filter { !shownIDs.contains($0) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("승인함").font(.title2.weight(.semibold))
                Spacer()
                if model.mailTask != nil {
                    Button("중지", action: model.stopMail)
                } else {
                    Button("지금 확인", action: model.processMailNow).disabled(model.activity != nil)
                }
            }
            Toggle("새 메일 자동 처리", isOn: $model.isAutomatic).toggleStyle(.switch)
            Text("전원이 연결되어 있고 Mail이 열려 있으면, Mac을 2분 넘게 쓰지 않을 때 새 메일을 정리합니다.")
                .font(.caption).foregroundStyle(.secondary)
            if let problem = model.mailProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
            } else if let status = model.mailStatus {
                HStack(alignment: .bottom, spacing: 12) {
                    FactoryView(pixelSize: 1, isBusy: true)
                    Text(status).foregroundStyle(.secondary)
                }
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

private struct InboxCard: View {
    let model: AppModel
    let item: InboxItem

    /// The open event, or the one that was just decided.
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
        .padding(14)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
    }
}
