import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - ReportReasonSheetView — 檢舉理由（design `LBReportReasonSheet`，D12）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖 — 檢舉理由）
// Design: `design/templates/minimal/moderation.jsx` `LBReportReasonSheet`：
//   `LBPSheetHeader`（標題「檢舉留言」＋關閉）／理由單選清單（padding 12×4、gap 12、14.5pt、
//   選中 bold；20pt 單選圈 2pt 邊框，選中為 accent 邊＋10pt 實心點）／補充說明（3 列、bgSunken、
//   1px stroke、圓角 10、13pt，右下 11pt「n/200」）／送出鈕（全寬、padding 12、圓角 10；
//   可送出 accent＋白字，否則 strokeStrong 底＋textFaint 字；送出中顯示「送出中…」並停用）／
//   聯絡信箱提示（11.5pt textFaint 置中）。
//
// 理由清單與標籤來自 `template.moderation.reportReasons`（標籤由後端依語系翻譯，**不走字串表**）；
// 送出時回傳 (reason id, 補充說明 trim 後)。聯絡信箱缺值時不畫提示列（後端恆有值，舊後端不啟用）。
// iOS-14-safe（內容區 ScrollView 由 `LBSheetScaffold` 的生產路徑提供；snapshot 路徑為 VStack）。

struct ReportReasonSheetView: View {
    @ObservedObject var l10n = ReferenceUILanguage.shared
    @Environment(\.lbSheetHeightUncapped) private var staticRender

    let theme: ReferenceUITheme
    let reasons: [SDKConfig.Moderation.ReportReason]
    let contactEmail: String?
    let submitting: Bool
    var onSubmit: ((_ reason: Int, _ note: String) -> Void)? = nil
    var onClose: (() -> Void)? = nil

    @State private var selected: Int?
    @State private var note: String

    /// `initialReason` / `initialNote` 播種初始 `@State`（snapshot / 預覽用；預設 nil / 空）。
    init(theme: ReferenceUITheme,
         reasons: [SDKConfig.Moderation.ReportReason],
         contactEmail: String?,
         submitting: Bool = false,
         initialReason: Int? = nil,
         initialNote: String = "",
         onSubmit: ((Int, String) -> Void)? = nil,
         onClose: (() -> Void)? = nil) {
        self.theme = theme
        self.reasons = reasons
        self.contactEmail = contactEmail
        self.submitting = submitting
        self.onSubmit = onSubmit
        self.onClose = onClose
        self._selected = State(initialValue: initialReason)
        self._note = State(initialValue: initialNote)
    }

    /// PURE：能否送出 = 已選理由且不在送出中。
    static func canSubmit(selected: Int?, submitting: Bool) -> Bool {
        selected != nil && !submitting
    }

    var body: some View {
        LBSheetScaffold(capFraction: ModerationTokens.reportReasonCap) {
            ModerationSheetHeader(theme: theme, title: Self.title, onClose: onClose)
        } bodyContent: {
            listContent
        } footer: {
            footer
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(LBAccessibilityID.moderationReportSheet)
    }

    /// 理由清單＋補充說明（internal 供結構測試走訪）。
    var listContent: some View {
        VStack(spacing: 4) {
            ForEach(reasons, id: \.id) { reason in reasonRow(reason) }
            noteBox.padding(.top, 8)
        }
        .padding(.horizontal, 20)
    }

    // MARK: Pieces

    /// 單一理由列（internal 供結構測試走訪）。
    func reasonRow(_ reason: SDKConfig.Moderation.ReportReason) -> some View {
        let on = selected == reason.id
        return Button(action: { selected = reason.id }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(on ? theme.accent : ModerationTokens.strokeStrong,
                                      lineWidth: ModerationTokens.radioStrokeWidth)
                    if on {
                        Circle().fill(theme.accent)
                            .frame(width: ModerationTokens.radioDotSize, height: ModerationTokens.radioDotSize)
                    }
                }
                .frame(width: ModerationTokens.radioSize, height: ModerationTokens.radioSize)
                Text(reason.label)
                    .font(.system(size: ModerationTokens.reasonFontSize * theme.fontScale,
                                  weight: on ? .bold : .medium))
                    .foregroundColor(theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(reason.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(LBAccessibilityID.moderationReportReason(reason.id))
    }

    private var noteBox: some View {
        ZStack(alignment: .bottomTrailing) {
            noteInput
                .frame(height: ModerationTokens.noteTextHeight)
                .padding(.top, 10)
                .padding(.horizontal, 12)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            Text(verbatim: "\(note.count)/\(ModerationCopy.noteLimit)")
                .font(.system(size: ModerationTokens.noteCounterFontSize * theme.fontScale))
                .foregroundColor(ModerationTokens.textFaint)
                .padding(.trailing, 10)
                .padding(.bottom, 8)
                .accessibilityIdentifier(LBAccessibilityID.moderationReportNoteCounter)
        }
        .background(
            RoundedRectangle(cornerRadius: ModerationTokens.noteCornerRadius)
                .fill(ModerationTokens.bgSunken))
        .overlay(
            RoundedRectangle(cornerRadius: ModerationTokens.noteCornerRadius)
                .stroke(ModerationTokens.stroke, lineWidth: 1))
    }

    /// 輸入區：生產路徑為 `UITextView` 包裝；snapshot 路徑（`ImageRenderer` 不繪製 UIKit-backed view）
    /// 改畫靜態 `Text`（placeholder 或已填內容），版面相同。
    @ViewBuilder
    private var noteInput: some View {
        ZStack(alignment: .topLeading) {
            if staticRender {
                Text(note.isEmpty ? Self.notePlaceholder : note)
                    .font(.system(size: ModerationTokens.noteFontSize * theme.fontScale))
                    .foregroundColor(note.isEmpty ? ModerationTokens.textFaint : theme.text)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ModerationNoteField(text: $note,
                                    fontSize: ModerationTokens.noteFontSize * theme.fontScale,
                                    textColor: UIColor(theme.text))
                if note.isEmpty {
                    Text(Self.notePlaceholder)
                        .font(.system(size: ModerationTokens.noteFontSize * theme.fontScale))
                        .foregroundColor(ModerationTokens.textFaint)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// 送出鈕＋聯絡信箱提示（internal 供結構測試走訪）。
    var footer: some View {
        let can = Self.canSubmit(selected: selected, submitting: submitting)
        return VStack(spacing: 10) {
            Button(action: {
                guard can, let reason = selected else { return }
                onSubmit?(reason, note.trimmingCharacters(in: .whitespacesAndNewlines))
            }) {
                Text(submitting ? Self.submittingLabel : Self.submitLabel)
                    .font(.system(size: 15 * theme.fontScale, weight: .bold))
                    .foregroundColor(can ? .white : ModerationTokens.textFaint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: ModerationTokens.submitCornerRadius)
                        .fill(can ? theme.accent : ModerationTokens.strokeStrong))
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!can)
            .accessibilityLabel(submitting ? Self.submittingLabel : Self.submitLabel)
            .accessibilityIdentifier(LBAccessibilityID.moderationReportSubmit)

            if let email = contactEmail, !email.isEmpty {
                Text(Self.contactHint(email: email))
                    .font(.system(size: 11.5 * theme.fontScale))
                    .foregroundColor(ModerationTokens.textFaint)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier(LBAccessibilityID.moderationReportContact)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: Localized copy

    static var title: String { ReferenceUIStrings.text("moderation_report_title") }
    static var notePlaceholder: String { ReferenceUIStrings.text("moderation_report_note_placeholder") }
    static var submitLabel: String { ReferenceUIStrings.text("moderation_report_submit") }
    static var submittingLabel: String { ReferenceUIStrings.text("moderation_report_submitting") }
    static func contactHint(email: String) -> String {
        ReferenceUIStrings.text("moderation_report_contact_hint", ["email": email])
    }
}
