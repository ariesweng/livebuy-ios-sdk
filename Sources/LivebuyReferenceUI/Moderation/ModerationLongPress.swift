import SwiftUI

// MARK: - ModerationLongPress — 觀眾留言氣泡的長按手勢（design `onLineLongPress`，D12）
//
// 只掛在**氣泡本身**（命中範圍僅限氣泡；其餘聊天疊層維持原本的穿透行為）。長按 > 450ms 觸發
// （設計稿 `setTimeout(..., 450)`）。同時提供 accessibility action（VoiceOver 不能長按），名稱為
// 長按選單的標題文案 `moderation_action_title`。`action == nil` → 原樣回傳（不掛手勢）。

extension ModerationTokens {
    /// 長按門檻（秒）。設計稿 `onPointerDown → setTimeout(450)`。
    static let longPressMinimumDuration: TimeInterval = 0.45
}

struct ModerationLongPressModifier: ViewModifier {
    let action: (() -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let action = action {
            content
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: ModerationTokens.longPressMinimumDuration) { action() }
                .accessibilityAction(named: Text(ReferenceUIStrings.text("moderation_action_title"))) { action() }
        } else {
            content
        }
    }
}

extension View {
    /// 觀眾留言氣泡的長按（留言檢舉與封鎖）；`action == nil` → 不掛手勢。
    func lbModerationLongPress(_ action: (() -> Void)?) -> some View {
        modifier(ModerationLongPressModifier(action: action))
    }
}
