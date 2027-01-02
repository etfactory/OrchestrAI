import Foundation
import OrchestrAICore

/// 다듬는 글. 다른 앱에서 고른 글이 담기므로 파일에는 저장하지 않는다.
struct PolishDraft: Equatable {
    var original = ""
    var style = TextPolisher.Style.polish
    var text = ""
    var isWriting = false
    var problem: String?

    /// 쓰다 만 글은 남기지 않는다. 선택한 글 위에 붙여 넣으면 뒷부분을 잃기 때문이다.
    mutating func stop() {
        guard isWriting else { return }
        (text, isWriting) = ("", false)
    }
}

extension AppModel {
    /// 다른 앱에서 고른 글을 받는다. 모델이 대화에 답하는 중이면 그 일을 끊지 않고 기다린다.
    func openPolish(_ text: String) {
        if polish.isWriting { cancel() }
        polish = PolishDraft(original: text, style: polish.style)
        quickTab = .polish
        if activity == nil {
            writePolish()
        } else {
            polish.problem = "다른 요청에 답하는 중입니다. 끝나면 ‘다듬기’를 눌러 주세요."
        }
    }

    func setPolishStyle(_ style: TextPolisher.Style) {
        polish.style = style
        if activity == nil, polish.original.nonBlank != nil { writePolish() }
    }

    func writePolish() {
        guard activity == nil else { return }
        (polish.text, polish.isWriting, polish.problem) = ("", true, nil)
        let (original, style) = (polish.original, polish.style)
        run(Activity(chatID: nil, status: "글을 다듬는 중…")) { [self] in
            do {
                let text = try await TextPolisher(model: engine).polish(original, as: style) { text in
                    await self.showPolish(text)
                }
                showPolish(text)
            } catch {
                guard !Task.isCancelled else { return }
                polish.stop()
                polish.problem = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            polish.isWriting = false
        }
    }

    private func showPolish(_ text: String) {
        guard !Task.isCancelled else { return }
        polish.text = text
    }
}
