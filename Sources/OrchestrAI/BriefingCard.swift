import AppKit
import OrchestrAICore
import SwiftUI

/// 승인함 맨 위에 보이는 오늘의 요약. 오늘 화면에서 고른 것만 나온다.
struct BriefingCard: View {
    private static let maxEvents = 3
    let model: AppModel
    let openDetails: () -> Void
    /// 화면을 열 때의 일정. 일정을 정하거나 시간이 지나 줄이 사라지면 아래 카드가 밀려 엉뚱한 것을 누를 수 있다.
    @State private var events: [EventProposal] = []

    private var alerts: AlertSettings { model.alerts }
    private var today: Date { model.calendar.startOfDay(for: model.clock) }
    private var currentEvents: [EventProposal] {
        model.library.events(on: model.clock, now: model.clock, calendar: model.calendar, in: model.calendarEvents)
    }
    private var showsAgenda: Bool { model.calendarEvents != nil || !events.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("오늘의 브리핑").font(.caption.bold()).foregroundStyle(Theme.accent)
                Spacer()
                Button("자세히 보기", action: openDetails).controlSize(.small)
            }
            if alerts.region != nil { weather }
            if showsAgenda { agenda }
            ForEach(alerts.newsSources, id: \.self) { source in
                // 언론사마다 한 줄씩 자리를 잡아 두어, 늦게 도착해도 아래 카드가 밀리지 않게 한다.
                if let headline = model.outside.headlines.first(where: { $0.source == source }) {
                    HeadlineRow(headline: headline, lineLimit: 1)
                } else {
                    HeadlineRow.layout(source: source.title, title: missingText).foregroundStyle(.secondary)
                }
            }
            if alerts.region == nil, alerts.newsSources.isEmpty, !showsAgenda {
                Text("‘자세히 보기’를 눌러 날씨 지역, 캘린더, 언론사를 고르면 여기에 나옵니다.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onAppear { events = currentEvents }
        .onChange(of: today) { events = currentEvents }
        .task(id: today) { await model.openToday() }
    }

    private var missingText: String { model.outsideTask == nil && !model.outside.problems.isEmpty ? "가져오지 못했습니다" : "가져오는 중…" }

    private var weather: some View {
        let weather = model.outside.weather
        return HStack(spacing: 10) {
            Image(systemName: weather?.symbol ?? "cloud").font(.title2).foregroundStyle(Theme.accent)
                .frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text([(model.outside.region ?? alerts.region)?.title, weather?.nowText].compactMap(\.self).joined(separator: " · "))
                    .font(.headline)
                Text(weather?.todayText ?? missingText).font(.callout)
            }
            .lineLimit(1)
        }
    }

    /// 카드를 연 뒤에 정한 일정도 줄은 남기되, 확정된 것처럼 보이지 않게 한다.
    private func note(for event: EventProposal) -> String? {
        guard event.status == .pending, !event.draft.isOver(at: model.clock, calendar: model.calendar) else { return nil }
        guard let current = currentEvents.first(where: { $0.draft == event.draft }) else { return "처리함" }
        return current.status == .pending ? EventRow.pendingNote : nil
    }

    @ViewBuilder private var agenda: some View {
        if events.isEmpty { Text("오늘 남은 일정이 없습니다").foregroundStyle(.secondary) }
        ForEach(Array(events.prefix(Self.maxEvents).enumerated()), id: \.offset) { _, event in
            EventRow(event: event, day: model.clock, calendar: model.calendar, note: note(for: event)).lineLimit(1)
        }
        if events.count > Self.maxEvents {
            Text("그 밖에 \(events.count - Self.maxEvents)건").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// 시각과 언론사 이름의 폭을 맞춰 일정과 헤드라인이 같은 자리에서 시작하게 한다.
private let rowLabelWidth: CGFloat = 76

/// 일정 한 줄. 오늘 화면에서도 쓴다.
struct EventRow: View {
    let event: EventProposal
    let day: Date
    let calendar: Calendar
    let note: String?
    static let pendingNote = "미확인"

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(event.draft.timeText(on: day, calendar: calendar))
                .foregroundStyle(.secondary).frame(width: rowLabelWidth, alignment: .leading)
            Text(event.draft.title)
            if let note { Text(note).font(.caption).foregroundStyle(Theme.accent) }
            if let location = event.draft.location?.nonBlank {
                Text(location).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// 누르면 기사를 여는 헤드라인 한 줄. 오늘 화면에서도 쓴다.
struct HeadlineRow: View {
    let headline: Headline
    var lineLimit: Int?

    var body: some View {
        Button { NSWorkspace.shared.open(headline.link) } label: {
            Self.layout(source: headline.source.title, title: headline.title).lineLimit(lineLimit)
        }
        .buttonStyle(HitAreaButtonStyle(minSize: 0))
        .help(headline.title)
        .accessibilityHint("브라우저에서 기사 열기")
    }

    static func layout(source: String, title: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(source).font(.caption).foregroundStyle(.secondary).frame(width: rowLabelWidth, alignment: .leading)
            Text(title).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
