import SwiftUI

// MARK: - ModerationTokens — 留言檢舉與封鎖四個畫面共用的設計 token
//
// Design: `design/templates/minimal/moderation.jsx`（D12）。顏色皆為設計稿 `theme.surface.*` 的
// 固定字面值（與 `AuthGateModalView` / `WinClaimModalView` 同一份，light mode），不隨 theme 解析；
// accent / text / background 來自解析後的 `ReferenceUITheme`。

enum ModerationTokens {
    /// `theme.surface.textDim`。
    static let textDim = Color(hex: "#6B6775") ?? Color.gray
    /// `theme.surface.textFaint`。
    static let textFaint = Color(hex: "#B6B2BE") ?? Color.gray.opacity(0.5)
    /// `theme.surface.stroke`（hairline 分隔線 / 輸入框邊框）。
    static let stroke = Color(hex: "#ECEAF0") ?? Color.gray.opacity(0.2)
    /// `theme.surface.strokeStrong`（單選圈 / 外框鈕邊框 / 停用鈕底）。
    static let strokeStrong = Color(hex: "#D8D5DE") ?? Color.gray.opacity(0.35)
    /// `theme.surface.bgSunken`（預覽框 / 取消鈕 / 輸入框 / 聯絡提示底色）。
    static let bgSunken = Color(hex: "#F4F4F6") ?? Color.gray.opacity(0.08)
    /// 設計稿封鎖列的危險色 `#EB6E5F`（與 `CartToastView.danger` 同值）。
    static let danger = Color(hex: "#EB6E5F") ?? Color.red

    // MARK: Long-press menu (`LBChatActionSheet`)
    static let rowVerticalPadding: CGFloat = 14
    static let rowHorizontalPadding: CGFloat = 20
    static let rowGap: CGFloat = 12
    static let rowFontSize: CGFloat = 15
    static let rowIconSize: CGFloat = 18
    static let previewCornerRadius: CGFloat = 10
    static let cancelCornerRadius: CGFloat = 10

    // MARK: Report reason (`LBReportReasonSheet`)
    static let radioSize: CGFloat = 20
    static let radioDotSize: CGFloat = 10
    static let radioStrokeWidth: CGFloat = 2
    static let reasonFontSize: CGFloat = 14.5
    static let noteCornerRadius: CGFloat = 10
    static let noteFontSize: CGFloat = 13
    static let noteCounterFontSize: CGFloat = 11
    /// 補充說明輸入區的內容高度（design `rows={3}` × 約 16pt 行高）。
    static let noteTextHeight: CGFloat = 48
    static let submitCornerRadius: CGFloat = 10

    // MARK: Terms dialog (`LBTermsConsentDialog`)
    static let termsWidthFraction: CGFloat = 0.82
    static let termsMaxWidth: CGFloat = 330
    static let termsCornerRadius: CGFloat = 18

    // MARK: Block list (`LBBlockListSheet`)
    static let avatarSize: CGFloat = 36
    static let blockListMinHeight: CGFloat = 120
    static let contactIconSize: CGFloat = 16

    // MARK: Sheet height caps (design `LBPBottomSheet heightPct`)
    static let chatActionCap: CGFloat = 0.34
    static let reportReasonCap: CGFloat = 0.78
    static let blockListCap: CGFloat = 0.52
}

// MARK: - Shared sheet header (`LBPSheetHeader`: 32 spacer | centered title 15 bold | 32 close)

struct ModerationSheetHeader: View {
    let theme: ReferenceUITheme
    let title: String
    var onClose: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 32, height: 32)
            Text(title)
                .font(.system(size: 15 * theme.fontScale, weight: .bold))
                .foregroundColor(theme.text)
                .frame(maxWidth: .infinity)
            SheetHeaderCloseButton(theme: theme, onTap: onClose)
        }
        .padding(.top, 10)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }
}
