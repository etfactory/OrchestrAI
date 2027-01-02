import OrchestrAICore
import SwiftUI

/// 그려진 부분만이 아니라 여백까지 모두 누를 수 있게 하고, 포인터를 올리면 흐리게 한다.
struct HitAreaButtonStyle: ButtonStyle {
    var minSize: CGFloat = 30
    var horizontalPadding: CGFloat = 0
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: minSize, minHeight: minSize)
            .contentShape(.rect)
            .opacity(labelOpacity(isPressed: configuration.isPressed))
            .onHover { isHovered = $0 }
    }

    private func labelOpacity(isPressed: Bool) -> Double {
        guard isEnabled else { return 0.4 }
        return isPressed ? 0.4 : isHovered ? 0.6 : 1
    }
}

struct IconButton: View {
    let title: String
    let systemImage: String
    var font: Font = .body
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(font)
            .foregroundStyle(Theme.accent)
            .buttonStyle(HitAreaButtonStyle())
            .help(title)
    }
}

/// 입력칸 뒤의 상자. 입력칸 자체는 한 줄 높이뿐이므로,
/// 상자 어디를 눌러도 입력을 시작하게 한다.
struct InputBackdrop: View {
    let color: Color
    let cornerRadius: CGFloat
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            RoundedRectangle(cornerRadius: cornerRadius).fill(color).contentShape(.rect(cornerRadius: cornerRadius))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// 일정과 메일을 감싸는 카드 모양.
    func card() -> some View {
        padding(14).background(Theme.surface, in: .rect(cornerRadius: 14))
    }
}

/// 값이 있는 동안 창을 띄우고, 창을 닫으면 값을 비운다.
@MainActor
func isPresented<Value>(_ item: Binding<Value?>) -> Binding<Bool> {
    Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
}

/// 시각 선택기는 날짜로, 설정은 자정부터 센 분으로 다룬다.
struct MinutePicker: View {
    let title: String
    let calendar: Calendar
    @Binding var minute: Int

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { calendar.date(atMinute: minute, of: .now) }, set: { minute = calendar.minuteOfDay(of: $0) }),
            displayedComponents: .hourAndMinute)
            .labelsHidden()
    }
}

/// 저장되지 않는 것을 모르고 계속 쓰지 않도록, 해결될 때까지 창 위쪽에 남는 안내.
struct StorageWarning: View {
    let model: AppModel
    /// 암호를 묻는 창은 메인 창에만 붙는다.
    var canRestore = false

    var body: some View {
        if let problem = model.storageProblem {
            HStack(alignment: .top) {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("지금 하는 일은 저장되지 않습니다").bold()
                        Text(problem).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                Spacer()
                if canRestore { Button("백업 가져오기…", action: model.startRestore) }
                Button("다시 열기", action: model.openLibrary)
                    .disabled(model.libraryWork != nil)
                    .help("저장된 대화를 다시 엽니다. 그사이에 한 일은 사라집니다")
            }
            .padding(12)
            .background(.red.opacity(0.35))
        }
    }
}

/// 메인 창에서 글과 카드가 차지하는 가장 넓은 폭.
let pageWidth: CGFloat = 680

extension View {
    /// 메인 창의 한 페이지를 가운데에 배치한다.
    func pageLayout(padding: CGFloat = 24) -> some View {
        frame(maxWidth: pageWidth, alignment: .leading).frame(maxWidth: .infinity).padding(padding)
    }
}
