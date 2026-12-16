import SwiftUI
import LivebuyUI

// MARK: - TermsConsentDialogView — 條款同意對話框（design `LBTermsConsentDialog`，D12）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖 — 條款同意）
// Design: `design/templates/minimal/moderation.jsx` `LBTermsConsentDialog`（比照暱稱 / 聯絡商家 modal）：
//   黑 0.55 scrim（點擊＝暫不同意）＋ 置中卡（寬 82%、上限 330、圓角 18、padding 24/22/18、
//   陰影 0 20 60 黑 0.3、gap 12）：標題（17 bold 置中）／內文（13、行高 1.6、textDim）／
//   「閱讀完整使用條款」連結（13 semibold accent 底線置中）／「同意並繼續」（accent 底、白字、bold 15）
//   ／「暫不同意」（透明底、textDim、semibold 14）。
//
// 純呈現；連結的開啟由容器處理（`onOpenTerms`）。`onOpenTerms == nil` 時**不畫連結**（後端沒給
// `terms_url` 或 URL 不可開時，不放一個點了沒反應的死連結）。iOS-14-safe。

struct TermsConsentDialogView: View {
    @ObservedObject var l10n = ReferenceUILanguage.shared

    let theme: ReferenceUITheme
    var onOpenTerms: (() -> Void)? = nil
    var onAgree: (() -> Void)? = nil
    var onDecline: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.55)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture { onDecline?() }
                    .accessibilityIdentifier(LBAccessibilityID.moderationTermsScrim)
                card
                    .frame(width: Self.cardWidth(containerWidth: geo.size.width))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(LBAccessibilityID.moderationTermsDialog)
    }

    /// PURE：卡片寬度 = 容器寬 × 0.82，上限 330（design `width:'82%', maxWidth: 330`）。
    static func cardWidth(containerWidth: CGFloat) -> CGFloat {
        min(containerWidth * ModerationTokens.termsWidthFraction, ModerationTokens.termsMaxWidth)
    }

    /// 卡片內容（internal 供結構測試走訪；`body` 的 `GeometryReader` closure 反射看不進去）。
    var card: some View {
        VStack(spacing: 12) {
            Text(Self.title)
                .font(.system(size: 17 * theme.fontScale, weight: .bold))
                .foregroundColor(theme.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Text(Self.body)
                .font(.system(size: 13 * theme.fontScale))
                .foregroundColor(ModerationTokens.textDim)
                .lineSpacing(5 * theme.fontScale)   // design line-height 1.6 on 13pt (≈ +5pt over the natural line)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if onOpenTerms != nil { linkButton }
            agreeButton
            declineButton
        }
        .padding(.top, 24)
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .background(RoundedRectangle(cornerRadius: ModerationTokens.termsCornerRadius).fill(theme.background))
        .shadow(color: Color.black.opacity(0.3), radius: 30, x: 0, y: 20)
    }

    private var linkButton: some View {
        Button(action: { onOpenTerms?() }) {
            Text(Self.linkLabel)
                .font(.system(size: 13 * theme.fontScale, weight: .semibold))
                .underline()
                .foregroundColor(theme.accent)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Self.linkLabel)
        .accessibilityIdentifier(LBAccessibilityID.moderationTermsLink)
    }

    private var agreeButton: some View {
        Button(action: { onAgree?() }) {
            Text(Self.agreeLabel)
                .font(.system(size: 15 * theme.fontScale, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent))
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Self.agreeLabel)
        .accessibilityIdentifier(LBAccessibilityID.moderationTermsAgree)
    }

    private var declineButton: some View {
        Button(action: { onDecline?() }) {
            Text(Self.declineLabel)
                .font(.system(size: 14 * theme.fontScale, weight: .semibold))
                .foregroundColor(ModerationTokens.textDim)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Self.declineLabel)
        .accessibilityIdentifier(LBAccessibilityID.moderationTermsDecline)
    }

    // MARK: Localized copy

    static var title: String { ReferenceUIStrings.text("moderation_terms_title") }
    static var body: String { ReferenceUIStrings.text("moderation_terms_body") }
    static var linkLabel: String { ReferenceUIStrings.text("moderation_terms_link") }
    static var agreeLabel: String { ReferenceUIStrings.text("moderation_terms_agree") }
    static var declineLabel: String { ReferenceUIStrings.text("moderation_terms_decline") }
}
