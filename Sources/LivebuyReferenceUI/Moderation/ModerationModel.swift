import SwiftUI
import Combine
import LivebuySDK
import LivebuyUI

// MARK: - ModerationModel — 留言檢舉與封鎖的 observable bridge（rb-ios-comment-moderation）
//
// Spec: `reference-ui-rendering/spec.md`（留言檢舉與封鎖 requirements）
// Design: 與 `PlayerShellModel` / `FeedWinModel` / `GapSurfacesModel` 同一模式 ——
// **唯讀 bridge、不持第二份 state**：所有 getter 現讀 view-model（`template.moderation`），
// template 的單一 coalesced `onChange` → `objectWillChange.send()` 觸發 SwiftUI 重讀。
// 使用者動作一律轉發 `DefaultModeration` 的公開方法；reference-ui **不**直接呼叫 core。
//
// 這層**只**把狀態 / outcome 轉成畫面與 toast 文案（view-model 不含文案）。

// MARK: - ModerationScreen — 目前該畫哪個畫面（純函式，由 `LBModerationState` 映射）

/// 狀態機狀態對應的畫面。純值型別（Equatable），供 overlay 與測試直接斷言。
enum ModerationScreen: Equatable {
    /// 沒有任何 moderation 畫面（含封鎖送出中——畫面已關、結果以 toast 回報）。
    case none
    /// 長按選單（被長按留言的預覽：暱稱 / 內文）。
    case chatAction(name: String?, text: String)
    /// 條款同意對話框。
    case terms
    /// 檢舉理由 sheet；`submitting` 為 true 時送出鈕顯示「送出中…」並停用。
    case reportReason(submitting: Bool)
    /// 封鎖名單 sheet（含載入中 / 空 / 失敗 / 列表）。
    case blockList(LBBlockListState)

    /// 以底部 sheet 呈現（其餘為置中對話框或不顯示）。
    var isSheet: Bool {
        switch self {
        case .chatAction, .reportReason, .blockList: return true
        case .none, .terms: return false
        }
    }

    /// PURE：`LBModerationState` → 畫面。
    static func resolve(_ state: LBModerationState) -> ModerationScreen {
        switch state {
        case .idle:
            return .none
        case .chatAction(let target):
            return .chatAction(name: target.name, text: target.text)
        case .termsConsent:
            return .terms
        case .reportReason:
            return .reportReason(submitting: false)
        case .submitting(_, let action):
            return action == .report ? .reportReason(submitting: true) : .none
        case .blockList(let list):
            return .blockList(list)
        }
    }
}

// MARK: - ModerationCopy — outcome → toast 文案（純函式，文案走字串表 `moderation_toast_*`）

/// 一則 toast 的內容。
struct ModerationToast: Equatable {
    let text: String
    /// true → 失敗樣式（`CartToastView` 的 error 變體）；false → 成功樣式。
    let isError: Bool
}

enum ModerationCopy {

    /// PURE：`LBModerationOutcome` → toast。`.rateLimited` 與 `.failed` 是**兩條不同文案**
    /// （檢舉太頻繁 vs. 一般失敗），不可併成同一句。`.blocked(name:)` 缺名稱時去掉多餘空白。
    static func toast(for outcome: LBModerationOutcome) -> ModerationToast {
        switch outcome {
        case .reported:
            return ModerationToast(text: ReferenceUIStrings.text("moderation_toast_reported"), isError: false)
        case .blocked(let name):
            let text = ReferenceUIStrings.text("moderation_toast_blocked", ["name": name ?? ""])
            return ModerationToast(text: text.trimmingCharacters(in: .whitespaces), isError: false)
        case .unblocked:
            return ModerationToast(text: ReferenceUIStrings.text("moderation_toast_unblocked"), isError: false)
        case .rateLimited:
            return ModerationToast(text: ReferenceUIStrings.text("moderation_toast_rate_limited"), isError: true)
        case .failed:
            return ModerationToast(text: ReferenceUIStrings.text("moderation_toast_failed"), isError: true)
        }
    }

    /// PURE：長按選單「封鎖 {name}」列標籤；缺名稱時去掉多餘空白。
    static func blockActionLabel(name: String?) -> String {
        ReferenceUIStrings.text("moderation_action_block", ["name": name ?? ""])
            .trimmingCharacters(in: .whitespaces)
    }

    /// PURE：封鎖名單列的時間顯示。後端回 `Y-m-d H:i:s`；設計稿顯示到分鐘，故去掉秒；
    /// 非預期格式原樣顯示。
    static func displayTime(_ raw: String) -> String {
        let chars = Array(raw)
        let isFull = chars.count == 19 && chars[4] == "-" && chars[7] == "-"
            && chars[10] == " " && chars[13] == ":" && chars[16] == ":"
        return isFull ? String(chars[0..<16]) : raw
    }

    /// PURE：把 `{email}` 已代入的整句切成（前, email, 後）三段，供畫面把信箱加粗。
    /// 找不到信箱（空 / 不在句中）→ 整句為前段。
    static func splitAroundEmail(_ sentence: String, email: String) -> (String, String, String) {
        guard !email.isEmpty, let range = sentence.range(of: email) else { return (sentence, "", "") }
        return (String(sentence[..<range.lowerBound]), email, String(sentence[range.upperBound...]))
    }

    /// PURE：補充說明上限（與 core 截斷值一致）。
    static let noteLimit = 200

    /// PURE：超過上限時截斷。
    static func clampedNote(_ note: String) -> String {
        note.count > noteLimit ? String(note.prefix(noteLimit)) : note
    }
}

// MARK: - ModerationModel

public final class ModerationModel: ObservableObject {

    /// 取得目前的 view-model；live 時從弱參考的 template 現讀，測試時直接注入。
    private let moderationProvider: () -> DefaultModeration?
    private weak var template: DefaultPlayerTemplate?
    private var observerToken: LBTemplateObserverToken?

    /// Live：綁定 template（**弱參考**，不 retain）；註冊獨立 observer，任何 moderation 狀態變化經
    /// template 的單一 coalesced `onChange` 觸發重繪。
    public init(template: DefaultPlayerTemplate) {
        self.template = template
        self.moderationProvider = { [weak template] in template?.moderation }
        self.observerToken = template.addObserver { [weak self] in
            self?.objectWillChange.send()
        }
    }

    /// 無 template 的 demo / 預設實例：入口全部關閉（`isEnabled == false`），所有動作 no-op。
    public init() {
        self.moderationProvider = { nil }
    }

    /// 測試用：直接注入 view-model（`DefaultModeration(service:termsStore:configProvider:)` 在
    /// `@testable import LivebuyUI` 下可建構）。
    init(moderationForTesting moderation: DefaultModeration) {
        self.moderationProvider = { moderation }
    }

    deinit {
        if let token = observerToken { template?.removeObserver(token) }
    }

    // MARK: Read-only mirrors

    /// 入口總開關（`sdkConfig.moderation?.enabled == true`）。無 view-model → false。
    public var isEnabled: Bool { moderationProvider()?.isModerationEnabled ?? false }
    /// 直播底部列「⋯」是否取代分享鈕、更多選單是否出現「封鎖名單」格。
    public var showsMoreButton: Bool { moderationProvider()?.showsMoreButton ?? false }
    public var contactEmail: String? { moderationProvider()?.contactEmail }
    public var termsUrl: String? { moderationProvider()?.termsUrl }
    public var reportReasons: [SDKConfig.Moderation.ReportReason] { moderationProvider()?.reportReasons ?? [] }

    /// 目前該畫的畫面（`LBModerationState` 的純函式映射）。
    var screen: ModerationScreen { ModerationScreen.resolve(moderationProvider()?.state ?? .idle) }
    var lastOutcome: LBModerationOutcome? { moderationProvider()?.lastOutcome }

    /// 這一列能否開長按選單（啟用 **且** 為一般觀眾留言）。
    public func canOpenActions(for item: LBFeedItem) -> Bool {
        moderationProvider()?.canOpenActions(for: item) ?? false
    }

    // MARK: Forwarders（皆轉發 view-model 公開方法；無 view-model → no-op）

    public func openActions(for item: LBFeedItem) { moderationProvider()?.openActions(for: item) }
    public func chooseReport() { moderationProvider()?.chooseReport() }
    public func declineTerms() { moderationProvider()?.declineTerms() }
    public func cancel() { moderationProvider()?.cancel() }
    public func clearOutcome() { moderationProvider()?.clearOutcome() }

    public func chooseBlock() {
        guard let m = moderationProvider() else { return }
        Task { await m.chooseBlock() }
    }

    public func acceptTerms() {
        guard let m = moderationProvider() else { return }
        Task { await m.acceptTerms() }
    }

    public func submitReport(reason: Int, note: String?) {
        guard let m = moderationProvider() else { return }
        Task { await m.submitReport(reason: reason, note: note) }
    }

    public func openBlockList() {
        guard let m = moderationProvider() else { return }
        Task { await m.openBlockList() }
    }

    public func unblock(blockId: String) {
        guard let m = moderationProvider() else { return }
        Task { await m.unblock(blockId: blockId) }
    }
}
