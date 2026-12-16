import SwiftUI
import SafariServices
import LivebuyUI

// MARK: - ModerationOverlayView — 留言檢舉與封鎖的畫面宿主（rb-ios-comment-moderation）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖）
// 在 `PlayerOverlayRootView` 的單一 ZStack 內、聊天 feed 之上組合：
//   • 底部 sheet（長按選單 / 檢舉理由 / 封鎖名單）——經共用 SheetKit `.lbBottomSheet`，一次只有一個；
//   • 條款同意對話框（置中卡＋scrim）；
//   • outcome toast（沿用 `CartToastView`，文案走 `moderation_toast_*`）。
//
// 狀態 ↔ 畫面：`ModerationScreen.resolve(model.state)`；使用者動作只轉發 `ModerationModel`
// （→ `DefaultModeration` 公開方法）。`lastOutcome` 出現時由本 view 取走並呼叫 `clearOutcome()`，
// toast 的 1.8s 顯示由本 view 的本地 `@State` 持有（view-model 的 outcome 一次性）。
//
// 未啟用 / 無 view-model → `screen == .none` 且無 outcome：什麼都不畫、不攔截任何 hit
// （與改動前逐像素相同）。被封鎖者本人的「被封鎖」**不存在任何提示**（影子模式，view-model 不提供）。

/// 畫面動作 → `ModerationModel` 的轉發表（純轉發，無自己的邏輯）。獨立成型別以便測試逐一呼叫、
/// 驗證每個動作確實打到對應的 view-model 方法。
struct ModerationSheetActions {
    let report: () -> Void
    let block: () -> Void
    /// 長按選單的「封鎖名單與聯絡我們」：先關掉選單再開名單（單一畫面語意）。
    let openBlockList: () -> Void
    let cancel: () -> Void
    let submit: (_ reason: Int, _ note: String) -> Void
    let unblock: (_ blockId: String) -> Void
    let agree: () -> Void
    let decline: () -> Void

    init(model: ModerationModel) {
        report = { model.chooseReport() }
        block = { model.chooseBlock() }
        openBlockList = { model.cancel(); model.openBlockList() }
        cancel = { model.cancel() }
        submit = { reason, note in model.submitReport(reason: reason, note: note) }
        unblock = { model.unblock(blockId: $0) }
        agree = { model.acceptTerms() }
        decline = { model.declineTerms() }
    }
}

struct ModerationOverlayView: View {
    @ObservedObject var model: ModerationModel
    let theme: ReferenceUITheme

    /// 最近一個「sheet 類」畫面：sheet 滑出動畫期間 `screen` 已回 `.none`，內容需維持到動畫結束。
    @State private var lastSheetScreen: ModerationScreen = .none
    /// 目前顯示中的 toast（本地）。
    @State private var toast: ModerationToast?
    @State private var toastDismiss: DispatchWorkItem?
    /// 條款連結以 `SFSafariViewController` 在 app 內呈現（`LBURLOpenPolicy` 判 `.inApp`）。
    @State private var presentedTermsURL: URL?

    var body: some View {
        let screen = model.screen
        return Color.clear
            .allowsHitTesting(false)
            .lbBottomSheet(theme: theme, isPresented: sheetBinding(for: screen), onDismiss: nil) {
                sheetContent(for: screen.isSheet ? screen : lastSheetScreen)
            }
            .overlay(termsOverlay(for: screen))
            .overlay(toastOverlay)
            .onChange(of: screen) { newValue in
                if newValue.isSheet { lastSheetScreen = newValue }
            }
            .onAppear { if screen.isSheet { lastSheetScreen = screen }; consumeOutcome() }
            .onChange(of: model.lastOutcome) { _ in consumeOutcome() }
            .sheet(isPresented: termsSafariBinding) {
                if let url = presentedTermsURL { SafariView(url: url) }
            }
    }

    // MARK: Sheet

    private func sheetBinding(for screen: ModerationScreen) -> Binding<Bool> {
        Binding(get: { screen.isSheet }, set: { if !$0 { model.cancel() } })
    }

    @ViewBuilder
    private func sheetContent(for screen: ModerationScreen) -> some View {
        switch screen {
        case .chatAction(let name, let text):
            let a = ModerationSheetActions(model: model)
            ChatActionSheetView(
                theme: theme, name: name, text: text,
                onReport: a.report, onBlock: a.block,
                onOpenBlockList: a.openBlockList, onCancel: a.cancel)
        case .reportReason(let submitting):
            let a = ModerationSheetActions(model: model)
            ReportReasonSheetView(
                theme: theme, reasons: model.reportReasons, contactEmail: model.contactEmail,
                submitting: submitting, onSubmit: a.submit, onClose: a.cancel)
        case .blockList(let state):
            let a = ModerationSheetActions(model: model)
            BlockListSheetView(
                theme: theme, state: state, contactEmail: model.contactEmail,
                onUnblock: a.unblock, onClose: a.cancel)
        case .none, .terms:
            EmptyView()
        }
    }

    // MARK: Terms dialog

    @ViewBuilder
    private func termsOverlay(for screen: ModerationScreen) -> some View {
        if screen == .terms {
            TermsConsentDialogView(
                theme: theme,
                onOpenTerms: Self.canOpen(termsRoute) ? { openTerms() } : nil,
                onAgree: ModerationSheetActions(model: model).agree,
                onDecline: ModerationSheetActions(model: model).decline)
                .transition(.opacity)
        }
    }

    /// 條款連結如何開（核心 `LBURLOpenPolicy` 判定；缺值 / 不可開 → `.none` → 不畫連結）。
    private var termsRoute: FeedWinOverlayView.LegalLinkRoute {
        guard let raw = model.termsUrl, !raw.isEmpty else { return FeedWinOverlayView.LegalLinkRoute.none }
        return FeedWinOverlayView.legalLinkRoute(for: raw)
    }

    /// PURE：該 route 是否可開。
    static func canOpen(_ route: FeedWinOverlayView.LegalLinkRoute) -> Bool {
        switch route {
        case .presentInApp, .openExternally: return true
        case .none: return false
        }
    }

    private func openTerms() {
        switch termsRoute {
        case .presentInApp(let url): presentedTermsURL = url
        case .openExternally(let url): UIApplication.shared.open(url)
        case .none: break
        }
    }

    private var termsSafariBinding: Binding<Bool> {
        Binding(get: { presentedTermsURL != nil }, set: { if !$0 { presentedTermsURL = nil } })
    }

    // MARK: Toast

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast = toast {
            CartToastView(theme: theme, label: toast.text, isError: toast.isError)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 96)
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier(LBAccessibilityID.moderationToast)
        }
    }

    /// 取走 view-model 的一次性 outcome：本地顯示 toast ~1.8s，並立刻 `clearOutcome()`。
    private func consumeOutcome() {
        guard let outcome = model.lastOutcome else { return }
        model.clearOutcome()
        toastDismiss?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
            toast = ModerationCopy.toast(for: outcome)
        }
        let work = DispatchWorkItem { withAnimation(.easeIn(duration: 0.18)) { toast = nil } }
        toastDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }
}
