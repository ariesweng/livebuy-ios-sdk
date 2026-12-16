import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - BlockListSheetView — 封鎖名單（design `LBBlockListSheet`，D12）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖 — 封鎖名單）
// Design: `design/templates/minimal/moderation.jsx` `LBBlockListSheet`：
//   `LBPSheetHeader`（標題「封鎖名單」＋關閉）／列表（每列：36pt 圓形首字頭像 bgSunken＋暱稱 14.5 bold
//   單行省略＋「封鎖於 {time}」11.5 textFaint＋「解除封鎖」外框膠囊；列間 hairline）／空狀態
//   （「目前沒有封鎖任何人」，垂直 padding 28、13.5 textFaint 置中）／聯絡提示（bgSunken、圓角 10、
//   mail 圖示 16 ＋ 12.5 textDim 文字，信箱加粗）。
//
// **設計稿未涵蓋的狀態**（view-model 有、設計稿沒畫）：
//   • `loading`：以系統 `ProgressView` 置中（最小高度 120，與空狀態同高，避免 sheet 高度跳動）。
//   • `failed`：沿用空狀態的版面，文案用既有字串表 `moderation_toast_failed`（「操作失敗，請稍後再試」）；
//     不另發明重試鈕（關閉後重新開啟即重試）。
// 聯絡提示在 loading / failed / empty / items 四個狀態下恆顯示。信箱缺值時不畫提示列。
//
// 純呈現；`onUnblock` / `onClose` 皆 optional。iOS-14-safe。

struct BlockListSheetView: View {
    @ObservedObject var l10n = ReferenceUILanguage.shared

    let theme: ReferenceUITheme
    let state: LBBlockListState
    let contactEmail: String?
    var onUnblock: ((_ blockId: String) -> Void)? = nil
    var onClose: (() -> Void)? = nil

    var body: some View {
        LBSheetScaffold(capFraction: ModerationTokens.blockListCap) {
            ModerationSheetHeader(theme: theme, title: Self.title, onClose: onClose)
        } bodyContent: {
            listContent
        } footer: {
            contactHint
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(LBAccessibilityID.moderationBlockListSheet)
    }

    /// 依狀態的列表 / 空 / 載入 / 失敗內容（internal 供結構測試走訪）。
    var listContent: some View {
        content
            .padding(.horizontal, 20)
            .frame(minHeight: ModerationTokens.blockListMinHeight, alignment: .top)
    }

    // MARK: Body by state

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: ModerationTokens.blockListMinHeight)
                .accessibilityIdentifier(LBAccessibilityID.moderationBlockListLoading)
        case .empty:
            message(Self.emptyText, id: LBAccessibilityID.moderationBlockListEmpty)
        case .failed:
            message(Self.failedText, id: LBAccessibilityID.moderationBlockListFailed)
        case .items(let items):
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.blockId) { index, item in
                    itemRow(item, isLast: index == items.count - 1)
                }
            }
        }
    }

    private func message(_ text: String, id: String) -> some View {
        Text(text)
            .font(.system(size: 13.5 * theme.fontScale))
            .foregroundColor(ModerationTokens.textFaint)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .accessibilityIdentifier(id)
    }

    /// 單列（internal 供結構測試走訪；`ForEach` 的 content closure 反射看不進去）。
    func itemRow(_ item: LBBlockedUser, isLast: Bool) -> some View {
        HStack(spacing: 12) {
            Text(Self.initial(of: item.name))
                .font(.system(size: 14 * theme.fontScale, weight: .bold))
                .foregroundColor(ModerationTokens.textDim)
                .frame(width: ModerationTokens.avatarSize, height: ModerationTokens.avatarSize)
                .background(Circle().fill(ModerationTokens.bgSunken))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name)
                    .font(.system(size: 14.5 * theme.fontScale, weight: .bold))
                    .foregroundColor(theme.text)
                    .lineLimit(1)
                Text(Self.blockedAt(item.time))
                    .font(.system(size: 11.5 * theme.fontScale))
                    .foregroundColor(ModerationTokens.textFaint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            unblockButton(item)
        }
        .padding(.vertical, 12)
        .overlay(Rectangle().fill(ModerationTokens.stroke).frame(height: 1).opacity(isLast ? 0 : 1),
                 alignment: .bottom)
        .accessibilityIdentifier(LBAccessibilityID.moderationBlockListRow(item.blockId))
    }

    private func unblockButton(_ item: LBBlockedUser) -> some View {
        Button(action: { onUnblock?(item.blockId) }) {
            Text(Self.unblockLabel)
                .font(.system(size: 13 * theme.fontScale, weight: .semibold))
                .foregroundColor(theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .overlay(Capsule().stroke(ModerationTokens.strokeStrong, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel("\(Self.unblockLabel) \(item.name)")
        .accessibilityIdentifier(LBAccessibilityID.moderationBlockListUnblock(item.blockId))
    }

    // MARK: Contact hint (always shown when an email exists)

    /// 聯絡提示列（internal 供結構測試走訪）。
    @ViewBuilder
    var contactHint: some View {
        if let email = contactEmail, !email.isEmpty {
            let parts = ModerationCopy.splitAroundEmail(Self.contactHintText(email: email), email: email)
            HStack(spacing: 8) {
                MailGlyph(size: ModerationTokens.contactIconSize, color: ModerationTokens.textDim)
                (Text(parts.0) + Text(parts.1).bold().foregroundColor(theme.text) + Text(parts.2))
                    .font(.system(size: 12.5 * theme.fontScale))
                    .foregroundColor(ModerationTokens.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(ModerationTokens.bgSunken))
            .padding(.top, 12)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(LBAccessibilityID.moderationBlockListContact)
        }
    }

    // MARK: Pure helpers

    /// PURE：頭像首字（大寫；空名稱 → 「?」，對齊設計稿 `(it.name || '?').slice(0,1).toUpperCase()`）。
    static func initial(of name: String) -> String {
        guard let first = name.first else { return "?" }
        return String(first).uppercased()
    }

    /// 「封鎖於 {time}」列文案（時間去掉秒）。
    static func blockedAt(_ rawTime: String) -> String {
        ReferenceUIStrings.text("moderation_blocklist_blocked_at", ["time": ModerationCopy.displayTime(rawTime)])
    }

    // MARK: Localized copy

    static var title: String { ReferenceUIStrings.text("moderation_blocklist_title") }
    static var emptyText: String { ReferenceUIStrings.text("moderation_blocklist_empty") }
    static var failedText: String { ReferenceUIStrings.text("moderation_toast_failed") }
    static var unblockLabel: String { ReferenceUIStrings.text("moderation_blocklist_unblock") }
    static func contactHintText(email: String) -> String {
        ReferenceUIStrings.text("moderation_blocklist_contact_hint", ["email": email])
    }
}
