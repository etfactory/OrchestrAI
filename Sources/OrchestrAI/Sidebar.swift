import OrchestrAICore
import SwiftUI

struct Sidebar: View {
    private enum NamePrompt {
        case create
        case rename(Project)
    }

    let model: AppModel
    @Binding var selection: MainView.Selection?
    @State private var namePrompt: NamePrompt?
    @State private var chatToDelete: Chat?
    @State private var closedProjects: Set<UUID> = []
    @AppStorage("showsProjects") private var showsProjects = true
    @AppStorage("showsChats") private var showsChats = true

    var body: some View {
        // Drawn by hand: the system list adds its own disclosure arrows.
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                LogoView(height: 30)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 20)
                SidebarRow(target: .newChat(projectID: nil), selection: $selection) {
                    Label("새 채팅", systemImage: "square.and.pencil")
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
        }
        .sheet(isPresented: isPresented($namePrompt)) {
            switch namePrompt {
            case .rename(let project):
                ProjectNameSheet(title: "프로젝트 이름 바꾸기", name: project.name) { model.renameProject(project.id, to: $0) }
            case .create, nil:
                ProjectNameSheet(title: "새 프로젝트", name: "") { model.addProject(named: $0) }
            }
        }
        .confirmationDialog("이 채팅을 삭제할까요?", isPresented: isPresented($chatToDelete), presenting: chatToDelete) { chat in
            Button("삭제", role: .destructive) { delete(chat) }
        } message: { chat in
            Text("‘\(chat.title)’ 채팅은 되돌릴 수 없습니다.")
        }
    }

    /// The arrow sits right after the title. Clicking either one shows or hides the section.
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

    /// Clicking the project name shows or hides its chats.
    @ViewBuilder private func projectRows(_ project: Project) -> some View {
        let isOpen = !closedProjects.contains(project.id)
        Button {
            closedProjects = closedProjects.symmetricDifference([project.id])
        } label: {
            Label(project.name, systemImage: isOpen ? "folder.fill" : "folder")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
        .buttonStyle(HitAreaButtonStyle(minSize: 0))
        .accessibilityValue(isOpen ? "펼쳐짐" : "접힘")
        .contextMenu { projectMenu(project) }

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
            SidebarRow(target: .chat(chat.id), selection: $selection) { Text(chat.title).lineLimit(1) }
                .contextMenu { chatMenu(chat) }
        }
    }

    @ViewBuilder private func projectMenu(_ project: Project) -> some View {
        Button("이름 바꾸기") { namePrompt = .rename(project) }
        Button("프로젝트 해제 (채팅은 유지)") {
            if selection == .newChat(projectID: project.id) { selection = .newChat(projectID: nil) }
            model.removeProject(project.id)
        }
    }

    @ViewBuilder private func chatMenu(_ chat: Chat) -> some View {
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

    private func isPresented<Value>(_ item: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

/// A row that dims on hover. The open chat gets a quiet gray highlight in place of the system's blue one.
private struct SidebarRow<Content: View>: View {
    let target: MainView.Selection
    @Binding var selection: MainView.Selection?
    @ViewBuilder let content: Content

    private var isSelected: Bool { selection == target }
    /// The start screen speaks for itself, so the top "새 채팅" row stays plain.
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

/// Asks for a name. The field and the two buttons share the same left and right edges.
private struct ProjectNameSheet: View {
    let title: String
    @State var name: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            TextField("이름", text: $name)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background { InputBackdrop(color: .black.opacity(0.35), cornerRadius: 10) { isFocused = true } }
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(isFocused ? Theme.accent : .white.opacity(0.16))
                }
                .focused($isFocused)
                .onSubmit(save)
            HStack(spacing: 10) {
                sheetButton("취소", background: .white.opacity(0.12), foreground: .primary) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                sheetButton("저장", background: Theme.accent, foreground: .black, action: save)
                    .disabled(trimmedName.isEmpty)
                    .opacity(trimmedName.isEmpty ? 0.45 : 1)
            }
        }
        .padding(20)
        .frame(width: 300)
        .onAppear { isFocused = true }
        .appStyle()
    }

    private func sheetButton(
        _ title: String, background: Color, foreground: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(foreground)
                .background(background, in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        onSave(trimmedName)
        dismiss()
    }
}
