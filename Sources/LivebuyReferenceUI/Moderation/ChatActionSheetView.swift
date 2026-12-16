import SwiftUI
import LivebuyUI

// MARK: - ChatActionSheetView — 長按留言選單（design `LBChatActionSheet`，D12）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖 — 長按選單）
// Design: `design/templates/minimal/moderation.jsx` `LBChatActionSheet`：
//   提示列（12pt textFaint）＋被長按留言預覽（bgSunken、圓角 10、13pt、單行省略、暱稱加粗）
//   ＋ 三列（檢舉留言 / 封鎖 {name} / 封鎖名單與聯絡我們，padding 14×20、gap 12、15pt semibold、
//   每列底部 hairline）＋「取消」鈕（bgSunken、圓角 10、bold 15）。
//
// 只回內容（由 `ModerationOverlayView` 放進 `.lbBottomSheet`）。純呈現：動作皆 optional closure，
// nil 時仍正常渲染（demo / snapshot）。iOS-14-safe（無 ScrollView / Lazy*）。

struct ChatActionSheetView: View {
    @ObservedObject var l10n = ReferenceUILanguage.shared

    let theme: ReferenceUITheme
    /// 被長按留言的暱稱（可能缺）與內文。
    let name: String?
    let text: String
    var onReport: (() -> Void)? = nil
    var onBlock: (() -> Void)? = nil
    var onOpenBlockList: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil

    var body: some View {
        LBSheetScaffold(capFraction: ModerationTokens.chatActionCap) {
            EmptyView()
        } bodyContent: {
            sheetContent
        } footer: {
            EmptyView()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(LBAccessibilityID.moderationActionSheet)
    }

    /// 選單內容（提示＋預覽＋三列＋取消）。internal 供結構測試走訪（`LBSheetScaffold` 把內容存成 closure，
    /// 反射看不進去）。
    var sheetContent: some View {
        VStack(spacing: 0) {
            intro
            row(icon: WarningGlyph(size: ModerationTokens.rowIconSize, color: theme.text),
                label: Self.reportLabel, color: theme.text,
                id: LBAccessibilityID.moderationActionReport, action: onReport)
            row(icon: BlockGlyph(size: ModerationTokens.rowIconSize, color: ModerationTokens.danger),
                label: ModerationCopy.blockActionLabel(name: name), color: ModerationTokens.danger,
                id: LBAccessibilityID.moderationActionBlock, action: onBlock)
            row(icon: PersonGlyph(size: ModerationTokens.rowIconSize, color: ModerationTokens.textDim),
                label: Self.blockListLabel, color: ModerationTokens.textDim,
                id: LBAccessibilityID.moderationActionBlockList, action: onOpenBlockList)
            cancelButton
        }
        .padding(.bottom, 8)
    }

    // MARK: Pieces

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.title)
                .font(.system(size: 12 * theme.fontScale))
                .foregroundColor(ModerationTokens.textFaint)
            preview
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    /// 留言預覽：`<b>{name}：</b>{text}`，單行尾端省略。
    private var preview: some View {
        let sep = ReferenceUIStrings.text("chat_name_separator")
        let prefix = (name?.isEmpty == false) ? Text((name ?? "") + sep).bold() : Text("")
        return (prefix + Text(text))
            .font(.system(size: 13 * theme.fontScale))
            .foregroundColor(theme.text)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: ModerationTokens.previewCornerRadius)
                .fill(ModerationTokens.bgSunken))
            .accessibilityIdentifier(LBAccessibilityID.moderationActionPreview)
    }

    private func row<Icon: View>(icon: Icon, label: String, color: Color,
                                 id: String, action: (() -> Void)?) -> some View {
        Button(action: { action?() }) {
            HStack(spacing: ModerationTokens.rowGap) {
                icon
                Text(label)
                    .font(.system(size: ModerationTokens.rowFontSize * theme.fontScale, weight: .semibold))
                    .foregroundColor(color)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ModerationTokens.rowHorizontalPadding)
            .padding(.vertical, ModerationTokens.rowVerticalPadding)
            .contentShape(Rectangle())
            .overlay(Rectangle().fill(ModerationTokens.stroke).frame(height: 1), alignment: .bottom)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var cancelButton: some View {
        Button(action: { onCancel?() }) {
            Text(Self.cancelLabel)
                .font(.system(size: 15 * theme.fontScale, weight: .bold))
                .foregroundColor(theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: ModerationTokens.cancelCornerRadius)
                    .fill(ModerationTokens.bgSunken))
        }
        .buttonStyle(PlainButtonStyle())
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityLabel(Self.cancelLabel)
        .accessibilityIdentifier(LBAccessibilityID.moderationActionCancel)
    }

    // MARK: Localized copy

    static var title: String { ReferenceUIStrings.text("moderation_action_title") }
    static var reportLabel: String { ReferenceUIStrings.text("moderation_action_report") }
    static var blockListLabel: String { ReferenceUIStrings.text("moderation_action_blocklist") }
    static var cancelLabel: String { ReferenceUIStrings.text("common_cancel") }
}
