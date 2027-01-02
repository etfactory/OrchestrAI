import OrchestrAICore
import SwiftUI

struct Sidebar: View {
    private enum NamePrompt {
        case create
        case rename(Project)
        case renameChat(Chat)
    }

    /// 긴 이름이 "…" 버튼과 겹치지 않게 한다.
    private static let menuSpace: CGFloat = 30

    let model: AppModel
    @Binding var selection: MainView.Selection?
    @State private var namePrompt: NamePrompt?
    @State private var chatToDelete: Chat?
    @State private var closedProjects: Set<UUID> = []
    @AppStorage("showsProjects") private var showsProjects = true
    @AppStorage("showsChats") private var showsChats = true

    var body: some View {
        // 직접 그린다. 시스템 목록은 펼침 화살표를 따로 붙이기 때문이다.
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                LogoView(height: 30)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 20)
                SidebarRow(target: .newChat(projectID: nil), selection: $selection) {
                    Label("새 채팅", systemImage: "square.and.pencil")
                }
                SidebarRow(target: .today, selection: $selection) {
                    Label("오늘", systemImage: "sun.max")
                }
                SidebarRow(target: .inbox, selection: $selection) {
                    CountLabel(title: "승인함", systemImage: "tray", count: model.waitingCount)
                }
                SidebarRow(target: .files, selection: $selection) {
                    CountLabel(title: "파일 정리", systemImage: "folder.badge.gearshape", count: model.library.waitingFiles.count)
                }
                SidebarRow(target: .documents, selection: $selection) {
                    Label("문서", systemImage: "doc.text.magnifyingglass")
                }
                SidebarRow(target: .watches, selection: $selection) {
                    Label("페이지 지켜보기", systemImage: "eye")
                }
                SidebarRow(target: .reports, selection: $selection) {
                    Label("작업 리포트", systemImage: "chart.bar.doc.horizontal")
                }
                SidebarRow(target: .plugins, selection: $selection) {
                    Label("플러그인", systemImage: "puzzlepiece.extension")
                }

                sectionTitle("프로젝트", isOpen: $showsProjects) {
                    IconButton(title: "프로젝트 추가", systemImage: "plus") {
                        showsProjects = true
                        namePrompt = .create
                    }
                }
                if showsProjects { ForEach(model.library.projects) { projectRows($0) } }

                sectionTitle("채팅", isOpen: $showsChats) { EmptyView() }
                if showsChats { chatRows(in: nil) }
            }
            .padding(10)
            .labelStyle(AlignedLabelStyle())
        }
        .sheet(isPresented: isPresented($namePrompt)) {
            switch namePrompt {
            case .rename(let project):
                NameSheet(title: "프로젝트 이름 바꾸기", name: project.name) { model.renameProject(project.id, to: $0) }
            case .renameChat(let chat):
                NameSheet(title: "채팅 이름 바꾸기", name: chat.title) { model.renameChat(chat.id, to: $0) }
            case .create, nil:
                NameSheet(title: "새 프로젝트", name: "") { model.addProject(named: $0) }
            }
        }
        .confirmationDialog("이 채팅을 삭제할까요?", isPresented: isPresented($chatToDelete), presenting: chatToDelete) { chat in
            Button("삭제", role: .destructive) { delete(chat) }
        } message: { chat in
            Text("‘\(chat.title)’ 채팅은 되돌릴 수 없습니다.")
        }
    }

    /// 화살표는 제목 바로 뒤에 둔다. 어느 쪽을 눌러도 구역을 펼치거나 접는다.
    private func sectionTitle(
        _ title: String, isOpen: Binding<Bool>, @ViewBuilder accessory: () -> some View
    ) -> some View {
        HStack {
            Button { isOpen.wrappedValue.toggle() } label: {
                HStack(spacing: 5) {
                    Text(title).font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                        .opacity(0.6)
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(HitAreaButtonStyle(horizontalPadding: 8))
            .accessibilityValue(isOpen.wrappedValue ? "펼쳐짐" : "접힘")
            Spacer()
            accessory()
        }
        .padding(.top, 10)
    }

    /// 프로젝트 이름을 누르면 그 안의 채팅을 펼치거나 접는다.
    @ViewBuilder private func projectRows(_ project: Project) -> some View {
        let isOpen = !closedProjects.contains(project.id)
        Button {
            closedProjects = closedProjects.symmetricDifference([project.id])
        } label: {
            Label(project.name, systemImage: isOpen ? "folder.fill" : "folder")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.trailing, Self.menuSpace)
                .padding(.vertical, 6)
        }
        .buttonStyle(HitAreaButtonStyle(minSize: 0))
        .accessibilityValue(isOpen ? "펼쳐짐" : "접힘")
        .rowMenu { projectMenu(project) }

        if isOpen {
            VStack(alignment: .leading, spacing: 2) {
                SidebarRow(target: .newChat(projectID: project.id), selection: $selection) {
                    Label("새 채팅", systemImage: "plus").foregroundStyle(.secondary)
                }
                chatRows(in: project.id)
            }
            .padding(.leading, 18)
        }
    }

    private func chatRows(in projectID: UUID?) -> some View {
        ForEach(model.library.chats(in: projectID)) { chat in
            SidebarRow(target: .chat(chat.id), selection: $selection) {
                Text(chat.title).lineLimit(1).padding(.trailing, Self.menuSpace - 8)
            }
            .rowMenu { chatMenu(chat) }
        }
    }

    @ViewBuilder private func projectMenu(_ project: Project) -> some View {
        Button("이름 바꾸기") { namePrompt = .rename(project) }
        Button("삭제 (채팅은 유지)", role: .destructive) {
            if selection == .newChat(projectID: project.id) { selection = .newChat(projectID: nil) }
            model.removeProject(project.id)
        }
    }

    @ViewBuilder private func chatMenu(_ chat: Chat) -> some View {
        Button("이름 바꾸기") { namePrompt = .renameChat(chat) }
        Menu("프로젝트로 이동") {
            Button("프로젝트 없음") { model.moveChat(chat.id, to: nil) }
            ForEach(model.library.projects) { project in
                Button(project.name) { model.moveChat(chat.id, to: project.id) }
            }
        }
        Button("삭제…", role: .destructive) { chatToDelete = chat }
    }

    private func delete(_ chat: Chat) {
        if selection == .chat(chat.id) { selection = .newChat(projectID: nil) }
        model.removeChat(chat.id)
    }
}

/// 아이콘마다 폭이 달라도 이름이 같은 자리에서 시작하게 한다.
private struct AlignedLabelStyle: LabelStyle {
    private static let iconWidth: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.frame(width: Self.iconWidth)
            configuration.title
        }
    }
}

/// 기다리는 것의 수를 오른쪽 끝에 보여 주는 이름.
private struct CountLabel: View {
    let title: String
    let systemImage: String
    let count: Int

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if count > 0 {
                Text("\(count)").font(.caption.bold()).foregroundStyle(Theme.accent)
                    .accessibilityLabel("확인할 항목 \(count)건")
            }
        }
    }
}

/// 포인터를 올리면 흐려지는 줄. 열린 채팅은 시스템의 파란색 대신 차분한 회색으로 표시한다.
private struct SidebarRow<Content: View>: View {
    let target: MainView.Selection
    @Binding var selection: MainView.Selection?
    @ViewBuilder let content: Content

    private var isSelected: Bool { selection == target }
    /// 시작 화면만 봐도 알 수 있으므로, 맨 위 "새 채팅" 줄은 강조하지 않는다.
    private var isHighlighted: Bool { isSelected && target != .newChat(projectID: nil) }

    var body: some View {
        Button { selection = target } label: {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.white.opacity(isHighlighted ? 0.14 : 0), in: .rect(cornerRadius: 8))
        }
        .buttonStyle(HitAreaButtonStyle(minSize: 0))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 포인터를 올린 줄의 끝에 작은 "…" 버튼을 보여 준다. 오른쪽 클릭으로도 같은 메뉴가 열린다.
private struct RowMenu<Items: View>: ViewModifier {
    @ViewBuilder let items: Items
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .contextMenu { items }
            .overlay(alignment: .trailing) {
                Menu { items } label: {
                    Image(systemName: "ellipsis").font(.body).frame(width: 20, height: 20).contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(.secondary)
                .padding(.trailing, 6)
                // 없애지 않고 숨기기만 한다. 없애면 열려 있는 메뉴까지 닫힌다.
                .opacity(isHovered ? 1 : 0)
                .help("이름 바꾸기 또는 삭제")
                .accessibilityLabel("더 보기")
            }
            .onHover { isHovered = $0 }
    }
}

private extension View {
    func rowMenu(@ViewBuilder _ items: () -> some View) -> some View { modifier(RowMenu(items: items)) }
}
