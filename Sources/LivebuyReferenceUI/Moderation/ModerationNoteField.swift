import SwiftUI
import UIKit

// MARK: - ModerationNoteField — 檢舉補充說明輸入區（design `<textarea rows=3>`，最多 200 字）
//
// 一個極薄的 `UITextView` 包裝（iOS 14 的 `TextEditor` 無法在不污染全域 `UITextView.appearance()` 的
// 前提下清除底色，而 SDK 不得動 host 的全域外觀）。透明底、無 inset、13pt；placeholder 以 SwiftUI
// `Text` 疊在上面。輸入超過 `ModerationCopy.noteLimit` 時截斷（包含貼上；輸入法組字中不截斷）。

struct ModerationNoteField: UIViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let textColor: UIColor

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.font = UIFont.systemFont(ofSize: fontSize)
        view.textColor = textColor
        view.isScrollEnabled = true
        view.accessibilityIdentifier = LBAccessibilityID.moderationReportNote
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        view.font = UIFont.systemFont(ofSize: fontSize)
        view.textColor = textColor
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ModerationNoteField
        init(_ parent: ModerationNoteField) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            // 組字中（marked text）不截斷，避免打斷輸入法；確定後才套上限。
            guard textView.markedTextRange == nil else { parent.text = textView.text; return }
            let clamped = ModerationCopy.clampedNote(textView.text)
            if clamped != textView.text { textView.text = clamped }
            parent.text = clamped
        }
    }
}
