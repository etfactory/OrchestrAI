import OrchestrAICore
import SwiftUI

/// 아침에 볼 것을 한 페이지에 모은 화면.
struct TodayView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let weather = model.outside.weather { WeatherCard(region: model.outside.region, weather: weather) }
                ForEach(model.outside.problems, id: \.self) { Text($0).font(.caption).foregroundStyle(.red) }
                AgendaCard(model: model)
                waitingCard
                if !model.outside.headlines.isEmpty { HeadlineCard(headlines: model.outside.headlines) }
                HealthCard(model: model)
                TodaySettings(model: model)
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .task(id: model.calendar.startOfDay(for: model.clock)) { await model.openToday() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("오늘").font(.title2.weight(.semibold))
                Text(model.clock.formatted(.dateTime.month().day().weekday(.wide).locale(.korean)))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(model.outsideTask == nil ? "새로 고침" : "가져오는 중…") {
                model.readCalendar()
                Task { await model.refreshOutside() }
            }
            .disabled(model.outsideTask != nil)
        }
    }

    private var waitingCard: some View {
        HStack {
            Label(
                model.waitingCount > 0 ? "확인을 기다리는 것 \(model.waitingCount)건" : "확인할 메일, 약속, 페이지 변화가 없습니다",
                systemImage: "tray")
            Spacer()
            if model.waitingCount > 0 { Button("승인함 열기") { model.selection = .inbox } }
        }
        .card()
    }
}

private struct WeatherCard: View {
    let region: Region?
    let weather: Weather

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: weather.symbol).font(.largeTitle).foregroundStyle(Theme.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text([region?.title, weather.nowText].compactMap(\.self).joined(separator: " · ")).font(.headline)
                Text(weather.todayText)
                Text("날씨 정보: Open-Meteo.com").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct AgendaCard: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("오늘 일정", on: model.clock)
            section("내일 일정", on: model.calendar.date(byAdding: .day, value: 1, to: model.clock) ?? model.clock)
            if model.calendarEvents == nil {
                HStack {
                    Text("지금은 OrchestrAI로 다룬 일정만 보입니다.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("캘린더 일정도 보기") { Task { await model.connectCalendar() } }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder private func section(_ title: String, on day: Date) -> some View {
        let events = model.library.events(on: day, now: model.clock, calendar: model.calendar, in: model.calendarEvents)
        Text(title).font(.headline)
        if events.isEmpty { Text("없습니다").foregroundStyle(.secondary) }
        ForEach(Array(events.enumerated()), id: \.offset) { _, event in
            EventRow(event: event, day: day, calendar: model.calendar, isPending: event.status == .pending)
        }
    }
}

private struct HeadlineCard: View {
    let headlines: [Headline]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("헤드라인").font(.headline)
            ForEach(headlines, id: \.link) { HeadlineRow(headline: $0) }
        }
        .card()
    }
}

private struct TodaySettings: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("받아 볼 것").font(.headline)
            RegionPicker(region: model.alerts.region) { region in Task { await model.setRegion(region) } }
            ForEach(NewsSource.allCases, id: \.self) { source in
                SettingRow(title: "\(source.title) 헤드라인", isOn: Binding(
                    get: { model.alerts.newsSources.contains(source) },
                    set: { isOn in Task { await model.setNews(source, isOn: isOn) } }))
            }
            BriefingSetting(model: model)
            Text("고른 지역의 대략적인 위치(약 1km 단위)가 날씨 서비스에 전달됩니다. 이 화면이나 승인함을 열거나 아침 브리핑을 만들 때만 연결하고, 메일과 일정은 밖으로 보내지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }
}
