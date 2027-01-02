import AppKit
import OrchestrAICore
import SwiftUI

/// 저장소를 고르고 작업 리포트를 보는 화면.
struct ReportsView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel

    private var canMake: Bool { !model.isModelBusy && !model.repositories.ids.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("작업 리포트").font(.title2.weight(.semibold))
                    Spacer()
                    Button("저장소 추가…", action: add)
                }
                Text("고른 Git 저장소의 커밋 기록을 읽어 한 일을 정리합니다. 이 Mac에서 만든 커밋만 세고, 저장소는 바꾸지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
                repositories
                HStack {
                    ForEach(WorkPeriod.allCases, id: \.self) { period in
                        Button(period.title) { model.makeReport(period) }.disabled(!canMake)
                    }
                    Spacer()
                    if let status = model.libraryWork { Text(status).foregroundStyle(Theme.accent) }
                    if model.reportTask != nil { Button("중지", action: model.stopReport) }
                }
                if let problem = model.reportProblem { Text(problem).foregroundStyle(.secondary) }
                ForEach(model.library.reports) { ReportCard(model: model, report: $0) }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var repositories: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.repositories.ids.isEmpty { Text("추가한 저장소가 없습니다.").foregroundStyle(.secondary) }
            ForEach(model.repositories.ids, id: \.self) { id in
                HStack {
                    Text(model.repositoryName(id))
                    Text(model.repositories.paths[id] ?? "").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("빼기") { model.repositories.forget(id) }.help("저장소는 그대로 두고 목록에서만 뺍니다")
                }
            }
            SettingRow(title: "매일 저절로 만들기", isOn: Binding(
                get: { model.alerts.makesReports }, set: { model.setAutomaticReports($0) }))
            Text("Mac을 2분 넘게 쓰지 않을 때 어제의 리포트를 만들고, 월요일에는 지난주의 리포트를 만듭니다. 전원이 연결되어 있어야 합니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func add() {
        guard let folder = chooseFile(.folder, message: "Git 저장소 폴더를 골라 주세요. .git 폴더가 바로 들어 있는 곳이어야 합니다.")
        else { return }
        Task { await model.addRepository(folder) }
    }
}

private struct ReportCard: View {
    let model: AppModel
    let report: WorkReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(report.title(calendar: model.calendar)).font(.headline)
                Spacer()
                Button("복사") { NSPasteboard.general.copy(report.text(calendar: model.calendar)) }
                Button("삭제", role: .destructive) { model.commit(model.library.removingReport(report.id)) }
            }
            ForEach(Array(report.repositories.enumerated()), id: \.offset) { _, work in RepositoryWorkView(work: work) }
            ForEach(report.problems, id: \.self) { Text($0).font(.caption).foregroundStyle(.red) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct RepositoryWorkView: View {
    let work: RepositoryWork
    @State private var showsCommits = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(work.name).bold()
                Text(work.countText).font(.caption).foregroundStyle(.secondary)
            }
            if let summary = work.summary {
                Text(summary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("커밋 \(work.commits.count)개 보기", isExpanded: $showsCommits) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(work.commits.enumerated()), id: \.offset) { Text($1.subject).textSelection(.enabled) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
