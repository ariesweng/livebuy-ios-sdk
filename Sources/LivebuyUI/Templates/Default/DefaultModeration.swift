import Foundation
import LivebuySDK

// MARK: - 留言檢舉與封鎖（sdk-comment-moderation-ios-template）
//
// Zero-pixel view-model（App Store Guideline 1.2）。承載 D12 設計稿的長按選單 / 檢舉理由 / 條款同意 /
// 封鎖名單四個畫面的**狀態與動作**；文案與像素屬 reference-ui。core（`Livebuy.reportComment` 等）不攔端點，
// 入口是否出現只在這一層（`isModerationEnabled`）。
//
// 影子模式：被商家封鎖 / 隱藏的作者本人仍看得到自己的留言，`removed` 不會通知他——本檔 **MUST NOT**
// 提供任何「你被封鎖」狀態或提示。

// MARK: - Public value types

/// 被選中的留言（長按選單的對象）。
public struct LBModerationTarget: Equatable {
    public let commentId: String
    /// 作者鍵（可能缺：自動留言 / 舊後端）。
    public let author: String?
    /// 作者暱稱（供 `.blocked(name:)` 回饋用）。
    public let name: String?
    public let text: String

    public init(commentId: String, author: String?, name: String?, text: String) {
        self.commentId = commentId
        self.author = author
        self.name = name
        self.text = text
    }

    /// 由 feed 列建立；不可檢舉的列（主播 / AI / 系統 / 缺 id）回 `nil`。
    public init?(item: LBFeedItem) {
        guard item.isReportable, let id = item.commentId else { return nil }
        self.init(commentId: id, author: item.author, name: item.userName, text: item.text)
    }
}

/// 條款同意通過後要接續的動作。
public enum LBModerationPendingAction: Equatable {
    case report
    case block
    /// 提前條款（進入主播放時彈出，`termsConsent` 的 `target` 為 `nil`）：沒有待續動作，
    /// 同意後直接回 `idle`、繼續觀看。名稱沿用舊稱（語意由「進聊天室」改為「進場」），為避免再次破壞公開型別而不改名。
    case enterChat
}

/// 封鎖名單畫面狀態。
public enum LBBlockListState: Equatable {
    case loading
    case empty
    case items([LBBlockedUser])
    case failed
}

/// 檢舉 / 封鎖流程狀態機（`idle → chatAction → [termsConsent] → reportReason → submitting → idle`；
/// `chatAction → [termsConsent] → submitting(block) → idle`；`idle → termsConsent(nil, .enterChat) → idle`
/// （提前條款）；`blockList(...)`）。`termsConsent` 的 `target` 只有 `.enterChat` 時為 `nil`。
public enum LBModerationState: Equatable {
    case idle
    case chatAction(LBModerationTarget)
    case termsConsent(LBModerationTarget?, pending: LBModerationPendingAction)
    case reportReason(LBModerationTarget)
    case submitting(LBModerationTarget, action: LBModerationPendingAction)
    case blockList(LBBlockListState)
}

/// 操作結果（**不含文案**，文案在 reference-ui）。
public enum LBModerationOutcome: Equatable {
    case reported
    case blocked(name: String?)
    case unblocked
    /// 檢舉太頻繁（`LBError.backendErrorCode == "rate_limited"`）。
    case rateLimited
    case failed
}

// MARK: - Injected seams (internal)

/// core 四個動作的注入縫（預設接 `Livebuy`；測試用 `Fake*`）。
protocol ModerationService {
    func report(videoId: String, commentId: String, reason: Int, note: String?) async throws
    func block(videoId: String, commentId: String) async throws -> LBBlockResult
    func unblock(blockId: String) async throws
    func fetchBlocked(shopId: String) async throws -> [LBBlockedUser]
}

struct LivebuyModerationService: ModerationService {
    func report(videoId: String, commentId: String, reason: Int, note: String?) async throws {
        try await Livebuy.reportComment(videoId: videoId, commentId: commentId, reason: reason, note: note)
    }
    func block(videoId: String, commentId: String) async throws -> LBBlockResult {
        try await Livebuy.blockUser(videoId: videoId, commentId: commentId)
    }
    func unblock(blockId: String) async throws {
        try await Livebuy.unblockUser(blockId: blockId)
    }
    func fetchBlocked(shopId: String) async throws -> [LBBlockedUser] {
        try await Livebuy.fetchBlockedUsers(shopId: shopId)
    }
}

/// 條款同意紀錄（只存裝置，後端不記錄）。
protocol ModerationTermsStore {
    var isAccepted: Bool { get }
    func markAccepted()
}

/// 預設實作：`UserDefaults`（key 與 `lb_guest_id` 等同命名風格）。裝置層級——`clearUser()` **不清**。
struct UserDefaultsModerationTermsStore: ModerationTermsStore {
    static let key = "lb_moderation_terms_accepted"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isAccepted: Bool { defaults.bool(forKey: Self.key) }
    func markAccepted() { defaults.set(true, forKey: Self.key) }
}

// MARK: - Pure logic

/// 狀態機事件（internal；公開動作各自對應一個事件）。
enum LBModerationEvent: Equatable {
    case openActions(LBModerationTarget)
    case chooseReport
    case chooseBlock
    case acceptTerms
    case declineTerms
    /// 進入主播放：提前彈條款（是否該彈由 `shouldPromptTerms` 決定）。
    case promptTermsOnEnter
    case beginReport
    case finish
    case cancel
    case openBlockList
    case blockListLoaded([LBBlockedUser])
    case blockListFailed
    case unblocked(blockId: String)
}

extension DefaultModeration {

    /// PURE：狀態轉移。不合法的 (state, event) 組合回傳原狀態（no-op）。
    static func reduce(_ state: LBModerationState, _ event: LBModerationEvent,
                       termsAccepted: Bool) -> LBModerationState {
        switch (state, event) {
        case (.idle, .openActions(let target)):
            return .chatAction(target)
        case (.idle, .openBlockList):
            return .blockList(.loading)
        case (.idle, .promptTermsOnEnter):
            return .termsConsent(nil, pending: .enterChat)
        case (.chatAction(let target), .chooseReport):
            return termsAccepted ? .reportReason(target) : .termsConsent(target, pending: .report)
        case (.chatAction(let target), .chooseBlock):
            return termsAccepted ? .submitting(target, action: .block) : .termsConsent(target, pending: .block)
        case (.termsConsent(let target, let pending), .acceptTerms):
            return resumeAfterTerms(state, target: target, pending: pending)
        case (.reportReason(let target), .beginReport):
            return .submitting(target, action: .report)
        case (.submitting, .finish):
            return .idle
        case (.termsConsent, .declineTerms):
            return .idle
        default:
            return reduceTail(state, event)
        }
    }

    /// PURE：條款同意後接續的狀態。`.enterChat` 回 `idle`（沒有待續動作）；`.report` / `.block` 缺 target
    /// （不應發生）時維持原狀態。
    private static func resumeAfterTerms(_ state: LBModerationState, target: LBModerationTarget?,
                                         pending: LBModerationPendingAction) -> LBModerationState {
        switch pending {
        case .enterChat: return .idle
        case .report: return target.map { .reportReason($0) } ?? state
        case .block: return target.map { .submitting($0, action: .block) } ?? state
        }
    }

    /// PURE：「已同意」的有效判定——host 自己處理條款（`.hostManaged`）視為已同意，否則看裝置紀錄。
    /// 所有可能進入 `termsConsent` 的路徑都經它。
    static func effectiveTermsAccepted(mode: LBModerationTermsMode, stored: Bool) -> Bool {
        mode == .hostManaged || stored
    }

    /// PURE：是否該在「進入主播放」時提前彈條款。只有 `idle`（不打斷其他 sheet / 對話框）、
    /// 商家啟用、尚未（有效）同意、本 session 未拒絕過、已進入主播放（`playing`）時為 true。
    static func shouldPromptTerms(enabled: Bool, termsAccepted: Bool, declinedThisSession: Bool,
                                  enteredMainPlayback: Bool, state: LBModerationState) -> Bool {
        guard case .idle = state else { return false }
        return enabled && !termsAccepted && !declinedThisSession && enteredMainPlayback
    }

    /// PURE：由標準化播放狀態推導「是否已進入主播放」。`playing` 為真；`loading`／`startScreenPlaying`
    /// （片頭）／`awaitingLive`（直播預告倒數）為假；其他（`buffering`／`paused`／`ended`／`error` 等）維持原值。
    static func nextEnteredMainPlayback(current: Bool, canonicalState: String) -> Bool {
        switch canonicalState {
        case "playing": return true
        case "loading", "startScreenPlaying", "awaitingLive": return false
        default: return current
        }
    }

    /// PURE：這次狀態轉移是不是使用者對條款的「拒絕」——只有明確按「暫不同意」（`declineTerms`，含檢舉 /
    /// 封鎖流程中的暫不同意）才算。同意、`cancel()` 關閉、換片 `reset()` 蓋掉都不算。
    static func isTermsRefusal(from state: LBModerationState, event: LBModerationEvent,
                               to next: LBModerationState) -> Bool {
        guard case .termsConsent = state, next == .idle else { return false }
        return event == .declineTerms
    }

    /// `reduce` 的後半（取消與封鎖名單），拆開維持單函式複雜度。
    private static func reduceTail(_ state: LBModerationState,
                                   _ event: LBModerationEvent) -> LBModerationState {
        switch (state, event) {
        case (.chatAction, .cancel), (.termsConsent, .cancel), (.reportReason, .cancel),
             (.blockList, .cancel):
            return .idle
        case (.blockList(.loading), .blockListLoaded(let items)):
            return .blockList(items.isEmpty ? .empty : .items(items))
        case (.blockList(.loading), .blockListFailed):
            return .blockList(.failed)
        case (.blockList(.items(let items)), .unblocked(let blockId)):
            let rest = items.filter { $0.blockId != blockId }
            return .blockList(rest.isEmpty ? .empty : .items(rest))
        default:
            return state
        }
    }

    /// PURE：錯誤 → outcome。`rate_limited` 在 core 沿用 `.chatRateLimited`，**必須**讀
    /// `backendErrorCode`；本機理由越界（`serverError(400)`，無 backend code）與其他錯誤歸 `.failed`。
    static func outcome(forError error: Error) -> LBModerationOutcome {
        if let e = error as? LBError, e.backendErrorCode == "rate_limited" { return .rateLimited }
        return .failed
    }

    /// PURE：訊息層級的可檢舉判定——只有一般觀眾留言（`.comment`）且帶非空 id。
    static func isReportable(kind: LBMessageKind, commentId: String?) -> Bool {
        kind == .comment && !(commentId ?? "").isEmpty
    }

    /// PURE：訊息層級要寫進 feed 列的 moderation 身分；不可檢舉的 kind 一律 `(nil, nil)`。
    static func identity(kind: LBMessageKind, id: String?, author: String?)
        -> (commentId: String?, author: String?) {
        guard kind == .comment else { return (nil, nil) }
        let commentId = (id ?? "").isEmpty ? nil : id
        return (commentId, author)
    }

    /// PURE：補充說明去頭尾空白，空字串 → nil（超過 200 字由 core 截斷）。
    static func normalizedNote(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }
}

// MARK: - View-model

/// 留言檢舉 / 封鎖 view-model（`template.moderation`）。所有狀態改變經 `onMutation` 併入 template 的
/// coalesced `onChange`。
public final class DefaultModeration {

    private(set) public var state: LBModerationState = .idle
    /// 最近一次操作結果；reference-ui 顯示後呼叫 `clearOutcome()`。
    private(set) public var lastOutcome: LBModerationOutcome?

    var onMutation: (() -> Void)?
    /// 封鎖成功後清畫面：`(authors, commentId)` → template 轉給 `activityFeed.removeChat`。
    var removeFromFeed: (Set<String>, Set<String>) -> Void = { _, _ in }
    var videoIdProvider: () -> String = { "" }
    var shopIdProvider: () -> String = { "" }

    private let service: ModerationService
    private let termsStore: ModerationTermsStore
    private let configProvider: () -> SDKConfig.Moderation?
    /// 判斷某作者鍵是不是「自己的」。預設走 core `Livebuy.isOwnAuthorKey`（純記憶體記錄，見該方法說明）；
    /// 測試可注入以免依賴全域 core 狀態。
    private let isOwnAuthor: (String?) -> Bool
    /// 條款模式（每次要決定時才讀，不快取：host 可能重呼 `configure`）。預設讀 core `Livebuy.moderationTermsMode`。
    private let termsModeProvider: () -> LBModerationTermsMode
    /// session = 本 `DefaultModeration` 實例的生命週期（隨 `DefaultPlayerTemplate` 建立 / 釋放）。
    /// 使用者在本 session 內明確按過「暫不同意」→ 不再提前詢問；非持久化。
    private var declinedTermsThisSession = false
    /// 播放器是否已進入主播放（標準化 `playing`）；由 template 餵入的狀態通知推導，換片 `reset()` 清除。
    private(set) var hasEnteredMainPlayback = false
    /// 本 session 已檢舉成功的留言 id，供新進（輪詢回聲 / 回放重建 / 還原快照）列過濾。
    private var reportedCommentIds: Set<String> = []
    /// 本 session 已封鎖的作者鍵（blockId → authors），供換片還原快照 / 回放重建 / 即時 push 過濾。
    private var blockedAuthorsByBlockId: [String: Set<String>] = [:]

    init(service: ModerationService = LivebuyModerationService(),
         termsStore: ModerationTermsStore = UserDefaultsModerationTermsStore(),
         configProvider: @escaping () -> SDKConfig.Moderation? = { (try? Livebuy.sdkConfig())?.moderation },
         isOwnAuthor: @escaping (String?) -> Bool = { Livebuy.isOwnAuthorKey($0) },
         termsModeProvider: @escaping () -> LBModerationTermsMode = { Livebuy.moderationTermsMode }) {
        self.service = service
        self.termsStore = termsStore
        self.configProvider = configProvider
        self.isOwnAuthor = isOwnAuthor
        self.termsModeProvider = termsModeProvider
    }

    // MARK: Config-derived flags

    /// 入口總開關：只有 `sdkConfig.moderation?.enabled == true` 才為 true（nil / false → 長按選單、⋯ 的封鎖名單格、
    /// 底部列 ⋯ 全部不該出現）。
    public var isModerationEnabled: Bool { configProvider()?.enabled == true }
    /// 直播底部列 ⋯ 鈕（取代分享鈕、分享收進選單）只在啟用時顯示。
    public var showsMoreButton: Bool { isModerationEnabled }
    public var contactEmail: String? { Self.nonEmpty(configProvider()?.contactEmail) }
    public var termsUrl: String? { Self.nonEmpty(configProvider()?.termsUrl) }
    public var reportReasons: [SDKConfig.Moderation.ReportReason] { configProvider()?.reportReasons ?? [] }
    /// 有效同意：裝置已同意，或 host 自己處理條款（`.hostManaged`）。
    public var hasAcceptedTerms: Bool { effectiveTermsAccepted }
    private var effectiveTermsAccepted: Bool {
        Self.effectiveTermsAccepted(mode: termsModeProvider(), stored: termsStore.isAccepted)
    }

    private static func nonEmpty(_ s: String?) -> String? { (s ?? "").isEmpty ? nil : s }

    /// 這一列能否開長按選單：啟用、為一般觀眾留言，**且**不是自己的留言。
    public func canOpenActions(for item: LBFeedItem) -> Bool {
        Self.canOpen(enabled: isModerationEnabled, reportable: item.isReportable,
                     author: item.author, isOwnAuthor: isOwnAuthor)
    }

    /// PURE：長按選單入口判定。自己的留言（`isOwnAuthor(author)`）不可長按；`author` 為 nil 時
    /// 交給 `isOwnAuthor`（core 對 nil 回 false），維持原判定。`isOwnAuthor` 只在前兩項皆成立時才被呼叫。
    static func canOpen(enabled: Bool, reportable: Bool, author: String?,
                        isOwnAuthor: (String?) -> Bool) -> Bool {
        enabled && reportable && !isOwnAuthor(author)
    }

    // MARK: Chat action → report / block

    /// 長按留言 → 選單。未啟用或不可檢舉 → no-op。
    public func openActions(for item: LBFeedItem) {
        guard canOpenActions(for: item), let target = LBModerationTarget(item: item) else { return }
        lastOutcome = nil
        apply(.openActions(target))
    }

    /// template 收到標準化播放狀態通知時呼叫：更新「是否已進入主播放」，並在 `playing` 通知時判定提前條款。
    func handlePlayerState(_ canonicalState: String) {
        hasEnteredMainPlayback = Self.nextEnteredMainPlayback(current: hasEnteredMainPlayback,
                                                              canonicalState: canonicalState)
        if canonicalState == "playing" { evaluateEntryPrompt() }
    }

    /// 進入主播放時由 `handlePlayerState` 呼叫（回到 `idle` 也會再判定）：商家啟用、尚未同意、
    /// `sdkManaged`、本 session 未拒絕過、已進入主播放時，進 `termsConsent(nil, .enterChat)`。非 `idle` 時不打斷。
    func evaluateEntryPrompt() {
        guard state == .idle, !declinedTermsThisSession, !effectiveTermsAccepted else { return }
        guard Self.shouldPromptTerms(enabled: isModerationEnabled, termsAccepted: false,
                                     declinedThisSession: false, enteredMainPlayback: hasEnteredMainPlayback,
                                     state: state) else { return }
        apply(.promptTermsOnEnter)
    }

    /// 選「檢舉」：首次需先條款同意，之後進理由畫面。
    public func chooseReport() {
        apply(.chooseReport)
    }

    /// 選「封鎖」：首次需先條款同意，已同意則直接呼叫 core。
    public func chooseBlock() async {
        apply(.chooseBlock)
        await runBlockIfSubmitting()
    }

    /// 條款「同意」：寫入裝置紀錄並接續原動作（檢舉 → 理由畫面；封鎖 → 呼叫 core；提前條款 → 回 `idle`）。
    public func acceptTerms() async {
        guard case .termsConsent = state else { return }
        termsStore.markAccepted()
        apply(.acceptTerms)
        await runBlockIfSubmitting()
    }

    /// 條款「不同意」：取消原動作（不寫紀錄）；本 session 內不再提前詢問。
    public func declineTerms() {
        apply(.declineTerms)
    }

    /// 理由畫面送出（`reason` 為 `reportReasons` 的 id；越界由 core 失敗 → `.failed`）。
    public func submitReport(reason: Int, note: String? = nil) async {
        guard case .reportReason(let target) = state else { return }
        apply(.beginReport)
        do {
            try await service.report(videoId: videoIdProvider(), commentId: target.commentId,
                                     reason: reason, note: Self.normalizedNote(note))
            hideReportedComment(target.commentId)
            finish(.reported)
        } catch {
            finish(Self.outcome(forError: error))
        }
    }

    /// 關閉任何選單 / 對話框 / 封鎖名單（送出中不可取消）。
    public func cancel() {
        apply(.cancel)
    }

    public func clearOutcome() {
        guard lastOutcome != nil else { return }
        lastOutcome = nil
        onMutation?()
    }

    /// 檢舉成功：記下 id 並從畫面移除該則（只動聊天列；冪等）。
    private func hideReportedComment(_ commentId: String) {
        reportedCommentIds.insert(commentId)
        removeFromFeed([], [commentId])
    }

    private func runBlockIfSubmitting() async {
        guard case .submitting(let target, .block) = state else { return }
        do {
            let result = try await service.block(videoId: videoIdProvider(), commentId: target.commentId)
            blockedAuthorsByBlockId[result.blockId, default: []].formUnion(result.authors)
            removeFromFeed(Set(result.authors + [target.author].compactMap { $0 }), [target.commentId])
            finish(.blocked(name: target.name))
        } catch {
            finish(Self.outcome(forError: error))
        }
    }

    // MARK: Block list

    /// 開封鎖名單（取目前 shop 的名單）；未啟用 → no-op。
    public func openBlockList() async {
        guard isModerationEnabled else { return }
        lastOutcome = nil
        apply(.openBlockList)
        guard case .blockList(.loading) = state else { return }
        do {
            let items = try await service.fetchBlocked(shopId: shopIdProvider())
            apply(.blockListLoaded(items))
        } catch {
            apply(.blockListFailed)
            setOutcome(Self.outcome(forError: error))
        }
    }

    /// 解除封鎖；成功後從列表移除並同步本 session 的封鎖作者集合。
    public func unblock(blockId: String) async {
        guard case .blockList(.items) = state else { return }
        do {
            try await service.unblock(blockId: blockId)
            blockedAuthorsByBlockId[blockId] = nil
            apply(.unblocked(blockId: blockId))
            setOutcome(.unblocked)
        } catch {
            setOutcome(Self.outcome(forError: error))
        }
    }

    // MARK: Session helpers (internal)

    /// 作者是否已被本 session 封鎖（換片還原快照 / 回放重建 / 即時 push 用，補伺服器過濾前的縫隙）。
    func isAuthorBlocked(_ author: String?) -> Bool {
        guard let author = author else { return false }
        return blockedAuthorsByBlockId.values.contains { $0.contains(author) }
    }

    /// 留言是否已被本 session 檢舉成功（還原快照 / 回放重建 / 即時 push 用）。
    func isCommentReported(_ commentId: String?) -> Bool {
        guard let id = commentId else { return false }
        return reportedCommentIds.contains(id)
    }

    /// 本 session 已檢舉的留言 id（還原快照後再清一次用）。
    var reportedIds: Set<String> { reportedCommentIds }

    /// 換片 / 釋放：回到 `idle`（目標留言屬於上一支影片）。封鎖作者集合是使用者層級，**保留**。
    func reset() {
        hasEnteredMainPlayback = false
        guard state != .idle || lastOutcome != nil else { return }
        state = .idle
        lastOutcome = nil
        onMutation?()
    }

    // MARK: Private

    private func apply(_ event: LBModerationEvent) {
        let next = Self.reduce(state, event, termsAccepted: effectiveTermsAccepted)
        guard next != state else { return }
        if Self.isTermsRefusal(from: state, event: event, to: next) { declinedTermsThisSession = true }
        // `cancel()` 關閉提前條款：只收起對話框，當次不重判（避免連彈），等下一次 `playing` 狀態通知再判定。
        var closedEntryPrompt = false
        if case .termsConsent(_, .enterChat) = state, event == .cancel { closedEntryPrompt = true }
        state = next
        onMutation?()
        if next == .idle, !closedEntryPrompt { evaluateEntryPrompt() }
    }

    /// 送出結束：只有仍在 `submitting`（沒被換片 reset 掉）才回報結果並回 idle。
    private func finish(_ outcome: LBModerationOutcome) {
        guard case .submitting = state else { return }
        lastOutcome = outcome
        apply(.finish)
    }

    private func setOutcome(_ outcome: LBModerationOutcome) {
        lastOutcome = outcome
        onMutation?()
    }
}
