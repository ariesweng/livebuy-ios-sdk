import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - LivebuyPlayer — turnkey drop-in player container
//
// The SDK `LivebuyPlayerViewController` is HEADLESS: it paints a black background + a
// video layer only, and `LivebuyUI` attaches a zero-pixel view-model. To SEE player
// chrome (header / rail / info panel / moments / product+feed overlays / chat composer)
// a host must overlay the reference-ui pixel layer on top of the video surface and wire
// every interaction back to the bound template. That assembly — proven in the Example's
// `LivebuyPlayerHost` — is what `LivebuyPlayer` PROMOTES into the package so a host gets
// it in ONE line:
//
//     LivebuyPlayer(videoId: "123")               // turnkey: all 13 seams defaulted
//     LivebuyPlayer(videoId: "123", config: cfg)  // override only what differs
//
// It is a PURE ASSEMBLY layer (governance: reference-ui MUST NOT add/modify view-models
// or pixels beyond composing existing surfaces): it only composes existing reference-ui
// surfaces + existing template/core forwarders. Dependency direction stays one-way
// `reference-ui → template (LivebuyUI) → core (LivebuySDK)`.
//
// `LivebuyPlayer` is the GOLDEN NAME (design D-0): most hosts want the assembled drop-in,
// so it gets the most intuitive name; the bare headless VC stays `LivebuyPlayerViewController`.
//
// OVERLAY COMPOSITION (R1, master `099a367`): ALL surfaces live in ONE `UIHostingController`
// hosting ONE `PlayerOverlayRootView` (a single ZStack). They MUST NOT be stacked as
// sibling hosting controllers — `_UIHostingView.hitTest` claims its entire bounds
// regardless of SwiftUI content, so a sibling on top swallows every touch meant for the
// layers below. Inside one hierarchy, SwiftUI hit-testing is content-based (passthrough
// where nothing is drawn), so the chrome below stays interactive.

/// Per-instance wiring for `LivebuyPlayer`. Every interaction closure is OPTIONAL with a
/// documented sensible default — a host that passes nothing still gets a working player
/// ("不 wire 也能跑"); passing a closure REPLACES that one default. Promoted from the
/// Example's `LivebuyPlayerHostConfig`.
public struct LivebuyPlayerConfig {

    /// The event listener attached to the player. The per-host divergence point (e.g.
    /// ExampleApp's QA stubs vs. ShopHost's commerce flows). Default: none (the SDK's own
    /// default flow only).
    public var eventListener: LivebuyEventListener?

    /// Top-right minimize tap. DEFAULT (R2): forwards to core `player.minimize()` — the
    /// architecturally-correct seam (today a safe no-op stub; activates when core ships the
    /// deferred in-app PiP transition). The in-app floating-preview collapse is a HOST
    /// presentation concern (it must dismiss the player's presenting sheet and raise a
    /// sibling overlay), so a host that wants it overrides `onMinimize` at its presentation
    /// layer — as both Example hosts do (ExampleApp → floating preview; ShopHost → close).
    public var onMinimize: (() -> Void)?

    /// Per-instance override of the global `Livebuy.shared?.enableDirectCloseButton` preference
    /// (`player-direct-close-button-core`), controlling `LivebuyPlayerPresenter`'s right-corner
    /// button (`rb-ios-player-direct-close-button`). `nil` (default) → resolves to the global
    /// preference (default `false`, i.e. existing minimize-to-floating-preview behavior); a
    /// non-nil value here overrides that global preference for THIS player instance only.
    ///
    /// - Resolves to `false` → the button draws the "minimize" icon (`PipGlyph`); tapping it
    ///   collapses to the floating preview (`isMinimized = true`) — existing behavior, unchanged.
    /// - Resolves to `true` → the button draws a "close" icon (`xmark`); tapping it directly
    ///   dismisses through the SAME path as the floating card's own close button, skipping the
    ///   floating-preview collapse entirely.
    ///
    /// Only meaningful when this config is used via `LivebuyPlayerPresenter`
    /// (`.livebuyPlayer(video:)`) — a direct `LivebuyPlayer` host has no floating-preview concept,
    /// so this flag does not change its own `onMinimize` default forwarding. See
    /// `resolvedEnableDirectCloseButton(configValue:globalValue:)` in `LivebuyPlayerPresenter.swift`.
    public var enableDirectCloseButton: Bool?

    /// Tap the video to unmute (REQ5c). Default: the bound template's `toggleMute()`
    /// (→ core engine) so playback produces sound. A host override still receives the
    /// bound template.
    public var onToggleMute: ((DefaultPlayerTemplate) -> Void)?

    /// Rail「商品」open-intent. Default: present the reference-ui `ProductListView` sheet,
    /// a row tap forwarding to `performProductTap` → the product-detail sheet. Receives the
    /// player VC, the bound product model, and the resolved theme.
    public var onOpenProductList: ((LivebuyPlayerViewController, ProductSheetsModel, ReferenceUITheme) -> Void)?

    /// Rail「聊天」toggle. The merged chat feed is composed always-on; default is a no-op
    /// (the telemetry chat-toggle event already fired).
    public var onShowChatFeed: (() -> Void)?

    /// LIVE「留言...」pill. Default: open + focus the on-demand chat composer (passed in so
    /// a host override can also react to / defer to the same composer). When the live is
    /// guest-comment-gated (`guest_comment == 0`) and the user is a guest, the default first
    /// raises the「請先登入」modal instead (rb-ios-live-comment-login-gate, 方案 A).
    public var onComment: ((ChatComposerController) -> Void)?

    ///「前往登入」CTA on the comment-gate「請先登入」modal → the HOST's own login flow (open a
    /// login screen, then `LivebuySDK.login(...)`). reference-ui NEVER logs in itself; nil → the
    /// CTA is inert (the modal still informs + dismisses). rb-ios-live-comment-login-gate.
    public var onLogin: (() -> Void)?

    /// Product tap from ANY of the drop-in's product entry points: the product-list rows
    /// (detail / add-to-cart / restock), the LIVE pinned card, and the VOD now-introducing card.
    /// Default: the core product-tap flow (`performProductTap` → SDK product-detail sheet). Set it
    /// to take over product taps entirely (e.g. open the host's own product page): the SDK detail
    /// sheet is then NOT opened from any of these entry points.
    /// (Before rb-ios-pinned-intro-card-product-tap-config, the pinned card and the
    /// now-introducing card bypassed this seam and always opened the SDK detail sheet.)
    public var onProductTap: ((LivebuyPlayerViewController, LBProduct) -> Void)?

    /// 頻道 / detail-footer 分享. Default (dropin-player-default-share-sheet, B 案): 先派
    /// `VIDEO_SHARE_REQUEST`（`performShare()`）讓有接事件的 host 自畫分享——**未被攔截**時才
    /// 退回預設，以 `PlayerShellModel.shareUrl`（= `channel.share_url`，頻道級不加 `?t=`）present
    /// 系統 `UIActivityViewController`（`shareUrl` 空 → no-op，不開空 sheet）。已 intercept 事件的
    /// host 零變更；未接者新增可用的預設分享。host 設此 closure → 完全覆蓋預設。
    public var onShare: ((LivebuyPlayerViewController) -> Void)?

    /// 商品列表列**縮圖**點擊 → 影片跳轉到該商品介紹時間（issue 5）. Default: `player.seek(seconds:
    /// Double(product.beginTime))`（VOD / replay 有效；live 由 core 略過；`beginTime == nil` 不 seek）.
    /// 收到 player VC + 該 `LBProduct`，host override 可改走自家深連結 / 章節跳轉。
    public var onSeekToProductIntro: ((LivebuyPlayerViewController, LBProduct) -> Void)?

    /// 商品列表列**分享鈕**點擊 → 系統分享，連結帶該商品介紹時間 `?t=beginTime`（issue 6）. Default:
    /// 以 `PlayerShellModel.shareUrl`（= `channel.share_url`）+ `?t=<beginTime>` present 系統
    /// `UIActivityViewController`；`shareUrl` 為空時退回 `performShare()`（channel-level 分享事件）.
    /// 收到 player VC + 該 `LBProduct`，host override 可改走自家分享流程。
    public var onShareProduct: ((LivebuyPlayerViewController, LBProduct) -> Void)?

    /// End-screen 立即觀看. Default: advance in place to the auto-next target (`next.first`).
    public var onWatchNext: ((LivebuyPlayerViewController, MomentsModel) -> Void)?

    /// 熱門卡 tap. Default: switch in place to that video (`LBHotItem.id`).
    public var onPickHot: ((LivebuyPlayerViewController, LBHotItem) -> Void)?

    /// 「現正直播」右緣半藥丸鈕 tap (rb-ios-live-now-pill). Default: switch in place to the
    /// currently-detected other live (mirrors `onPickHot`'s default action). Receives the
    /// `LBVideoItem` `LiveNowPollController` had detected AT TAP TIME.
    public var onGoLive: ((LivebuyPlayerViewController, LBVideoItem) -> Void)?

    /// Whether the "現正直播" (go-to-live) pill turnkey-wires itself
    /// (`ios-live-now-pill-auto-shopid-turnkey`). DEFAULT `true`: the pill's
    /// `LiveNowPollController` self-wires to `LivebuySDK.currentShopId()` (the shop
    /// `configure(shopId:)` was last called with) unless `shopId` below explicitly overrides it
    /// — no host wiring required. Set `false` to disable the feature outright (no
    /// `LiveNowPollController` polling, zero extra API calls) regardless of `shopId`.
    public var showsLiveNowPill: Bool = true

    /// EXPLICIT OVERRIDE for the shop code the "現正直播" pill (`rb-ios-live-now-pill`) polls —
    /// only needed when you want the pill to watch a **different** shop than the one
    /// `configure(shopId:)` was called with. DEFAULT `nil`: when `showsLiveNowPill` is `true`
    /// (the default), the effective shop id automatically falls back to
    /// `LivebuySDK.currentShopId()`, so most hosts never need to set this field at all. This
    /// drives a SEPARATE `LiveNowPollController` instance from `LivebuyLiveEntry`'s — the two
    /// drop-in surfaces stay decoupled, neither shares state nor a poll cadence with the other.
    public var shopId: String?

    /// Start-screen 跳過. Default: `skipStart()`.
    public var onSkip: ((LivebuyPlayerViewController) -> Void)?

    /// End-screen 取消. Default: `cancelAutoNext()` (stop the countdown, NOT a dismiss).
    public var onCancel: ((LivebuyPlayerViewController) -> Void)?

    /// Error 重試. Default: reload what the player is actually SHOWING (an in-place switch
    /// may have moved off the cover's id).
    public var onRetry: ((LivebuyPlayerViewController) -> Void)?

    /// Moment dismiss. Default: `dismiss(animated:)`.
    public var onDismiss: ((LivebuyPlayerViewController) -> Void)?

    /// Whether `PlayerShellView` paints its opaque background placeholder. Default `false`
    /// (overlaying a real video surface — painting it would cover the video).
    public var paintsBackgroundPlaceholder: Bool = false

    /// Whether to show the one-time gesture hint. Default `false` — the container persists
    /// nothing; a host that wants once-per-install behavior computes this in its config.
    public var showGestureHints: Bool = false

    /// Whether the PlayerHeader top bar shows the live viewer count. Default `true`
    /// (existing behavior). Set `false` to hide the viewer count even while live / replay
    /// (rb-ios-hide-viewer-count-config). This is a pure render-side gate — the core /
    /// view-model `viewerCount` data pipeline (`channel.watchNum` → `MomentState.viewerCount`)
    /// is unaffected; the LIVE pill is unaffected.
    public var showViewerCount: Bool = true

    /// Whether the PlayerHeader title MAY marquee-scroll when it overflows. Default `true`
    /// (rb-ios-video-title-scroll) — the backend's own default for `extensions.video_title_scroll`
    /// (`1`, when the merchant never set it) and this module's existing behavior, so an existing
    /// host is unchanged.
    ///
    /// This is the merchant's `/admin/additional` setting, NOT a host styling preference: read it
    /// from `sdkConfig.extensions["video_title_scroll"]?.value` and convert it through
    /// `LBVideoTitleScroll.normalized(_:)` — the single entry point that decides what a malformed
    /// or absent value means, so all four platforms agree on that boundary. The container never
    /// reads `sdkConfig.extensions` itself (`extensions` is an opaque raw bag the SDK MUST NOT
    /// interpret; reading + injecting is the host's job).
    ///
    /// ⚠️ `false` means "do not scroll", NOT "do not show" — the backend contract says so
    /// explicitly. The title keeps its row, its single line, its tail ellipsis and its exact
    /// height; only the scrolling stops. Whether there is anything to scroll in the first place
    /// stays 100% content-measured and is unaffected by this flag.
    public var titleScroll: Bool = true

    /// Whether the product sheets show the「只剩庫存 N 組」remaining-stock caption next to the qty
    /// stepper. Default `true` (rb-ios-show-stock-caption-toggle) — this module's behavior before
    /// the flag existed, so an existing host is unchanged.
    ///
    /// This is the merchant's `/admin/additional` setting, NOT a host styling preference: read it
    /// from `sdkConfig.extensions["show_stock"]?.value` and convert it through
    /// `LBShowStock.normalized(_:)` — the single entry point that decides what a malformed or absent
    /// value means, so all four platforms agree on that boundary. The container never reads
    /// `sdkConfig.extensions` itself (`extensions` is an opaque raw bag the SDK MUST NOT interpret;
    /// reading + injecting is the host's job).
    ///
    /// ⚠️ Unlike `titleScroll`, the backend contract does NOT declare a default for `show_stock`
    /// (it「直接取商家該欄位的值」). The `true` default here is justified by「既有畫面不變」only —
    /// do NOT restate it as "the backend default is 1".
    ///
    /// ⚠️ `false` hides only the remaining-stock COUNT. It is not an availability switch: the
    /// 「已售完」treatment and the restock sheet's「尚無庫存」are unaffected, and on a sold-out
    /// product this flag is a no-op (the caption is already hidden).
    public var showStock: Bool = true

    /// Whether the header's subscribe affordance (the small +/✓ badge overlaid on the avatar,
    /// `PlayerHeaderBarView.subscribeBadge`) renders at all. Default `false` — HIDDEN unless a
    /// host opts in (rb-ios-subscribe-favorite-visibility-toggle, product decision: 訂閱功能改為
    /// 預設關閉隱藏，host 可設定開啟顯示). Pure client-side render-visibility gate: the underlying
    /// subscribe FEATURE (`simulateSubscribeTap` / `PlayerShellModel.toggleSubscribe()` → core +
    /// `SUBSCRIBE_CHANGED`) is completely UNCHANGED and keeps working — a host that hides the
    /// badge can still drive subscribe state through its own UI. Unlike `showViewerCount` /
    /// `titleScroll` / `showStock` above (which mirror an existing merchant/backend setting and
    /// default `true` to preserve prior behavior), this flag has NO backend counterpart —
    /// `sdkConfig` is untouched by this change — and its default is intentionally the OPPOSITE
    /// direction (opt-in, not opt-out).
    ///
    /// Delivered to `PlayerHeaderBarView` via `SwiftUI.Environment` (`\.lbShowSubscribe`,
    /// injected once at the overlay root next to `continuousAnimationGate` /
    /// `PowerProfileMotionEnvironment`) rather than a `PlayerShellModel` field + explicit
    /// `PlayerHeaderBarView` init parameter — the pattern `showViewerCount` / `titleScroll` /
    /// `showStock` above use — because this change's scope is `LivebuyPlayer.swift` +
    /// `PlayerHeaderBarView.swift` + `ProductDetailSheetView.swift` only and MUST NOT touch
    /// `PlayerShellModel.swift` / `PlayerShellView.swift`. The environment key's own default
    /// (`PlayerHeaderBarView.swift`'s `lbShowSubscribe`) is `true`, so every OTHER construction
    /// path (direct `PlayerHeaderBarView` use, `demo(...)`, existing snapshot / unit tests) keeps
    /// showing the badge, byte-identical to before this change — only `LivebuyPlayer` explicitly
    /// overrides it with this (now `false`-by-default) config value.
    public var showSubscribe: Bool = false

    /// Whether the product-detail sheet's inline 收藏（到貨追蹤 type=1）toggle
    /// (`ProductDetailSheetView.favButtonInline`, plus its preceding hairline divider) renders at
    /// all. Default `false` — HIDDEN unless a host opts in (rb-ios-subscribe-favorite-visibility-
    /// toggle, same product decision as `showSubscribe`: 商品收藏功能改為預設關閉隱藏). Pure
    /// client-side render-visibility gate: the underlying favorite / await-restock feature
    /// (`ProductSheetsModel.toggleFavorite` → `DefaultGoodsTracking.toggleAwait(_:)`) is
    /// completely UNCHANGED. No backend counterpart (`sdkConfig` is untouched); the default is
    /// intentionally opt-in, the opposite direction from `showStock` above.
    ///
    /// Delivered to `ProductDetailSheetView` via `SwiftUI.Environment` (`\.lbShowFavorite`,
    /// injected at the same overlay-root call site as `showSubscribe`) for the identical
    /// file-scope reason — this change MUST NOT touch `ProductSheetsModel.swift` /
    /// `ProductSheetsOverlayView.swift`. The environment key's own default is `true`, so every
    /// OTHER construction path (direct `ProductDetailSheetView` use, `demo(...)`, existing
    /// snapshot / unit tests) keeps showing the button, byte-identical to before this change —
    /// only `LivebuyPlayer` overrides it with this (now `false`-by-default) config value.
    public var showFavorite: Bool = false

    /// Fired when an IN-PLACE switch (hot-pick / watch-next) changes the shown
    /// video, with the NEW video id (R3), so a host can keep its own "current video" state
    /// in sync (e.g. a minimized preview shows the right video). Default `nil`.
    public var onVideoSwitched: ((String) -> Void)?

    /// Like `onVideoSwitched`, but carries the new video as a full `LBVideoItem` — the id PLUS
    /// the REAL `cover` / `title` resolved from the adjacency nav item (swipe) / hot item
    /// (hot-pick) / next item (watch-next) that drove the switch. A host-bound video mirror (the
    /// `livebuyPlayer(video:)` minimized floating preview card's `video`) consumes this so the
    /// card shows the SWITCHED video's REAL thumbnail — not a placeholder. Fired together with
    /// `onVideoSwitched(id)` on every in-place switch (with an empty `cover` only in the rare
    /// case the switch target is not an adjacency / hot / next item). Default `nil`.
    public var onVideoSwitchedItem: ((LBVideoItem) -> Void)?

    /// Fired whenever the CURRENTLY SHOWN video's authoritative live status changes
    /// (`PlayerShellModel.onLiveStatusChange` — channel-load-driven, edge-triggered), carrying
    /// the new value. This is DISTINCT from `onVideoSwitchedItem`'s `LBVideoItem.liveStatus`,
    /// which is only a switch-time GUESS built from the PRE-switch channel (adjacency nav / hot
    /// / next items carry no per-item `liveStatus`) and never self-corrects once fired. A
    /// host-bound "is the shown video live" mirror (e.g. the `livebuyPlayer(video:)` minimized
    /// floating preview card's LIVE/VOD badge) SHOULD consume THIS instead, so it never drifts
    /// permanently stale after an in-place switch whose real post-switch status differs from the
    /// guess (e.g. live→VOD) — rb-ios-floating-card-live-status-sync. Default `nil`.
    public var onLiveStatusChange: ((Bool) -> Void)?

    /// The design that composes the overlay surfaces (D-decouple). DEFAULT: `MinimalDesign` —
    /// the existing minimal composition, pixel-for-pixel unchanged. A host supplies a custom
    /// `ReferenceUIDesign` to compose a whole different design (layout + surfaces, beyond what
    /// the thin `ReferenceUITheme` palette can express); the container delegates to it and
    /// never instantiates concrete surface types itself. Backend-selected design is a follow-up.
    public var design: ReferenceUIDesign = MinimalDesign()

    /// One-shot initial seek target (seconds) for THIS `LivebuyPlayer` instance's FIRST load —
    /// e.g. host opens a specific video straight from a product page and wants playback to jump
    /// to a product-intro timestamp without the host driving the underlying
    /// `LivebuyPlayerViewController` itself. Pure forward to core `load(videoId:startAt:)`
    /// (`player-load-initial-seek-core`); reference-ui does not re-implement any of its
    /// consume/clear logic (intro-aware, live silently dropped, one-shot). Default `nil` — no
    /// initial seek, byte-identical to pre-existing behavior. Applied ONLY at the container's
    /// FIRST build (`startPlayback`); every in-place switch path (host `videoId` prop change,
    /// live-now / watch-next / hot-pick / retry / recommendation switch-video) intentionally
    /// does NOT forward this value — see `rb-ios-player-initial-seek` design.md D1.
    public var initialSeekSeconds: Double?

    public init() {}
}

/// 留言 pill 預設 gating（純函式，與容器 `onComment` closure 共用一份；問題 2）：暱稱**尚未選名**
/// （`!isLoggedIn && displayName.isEmpty`）→ 回 `true`，容器先呈現 設定暱稱 modal；已選名（訪客經
/// `setGuestNickname` 設名 → `displayName` 非空）或已登入 → 回 `false`，直接開 composer。
/// host 自訂 `config.onComment` 時 MUST NOT 經此函式（完全接管、不套 gating）。
/// rb-ios-nickname-modal-use-guest-nickname（改用 `displayName` 而非僅 `isLoggedIn`，因設名走
/// `setGuestNickname` 後訪客仍 `isLoggedIn == false`）。
func liveCommentRequiresNickname(isLoggedIn: Bool, displayName: String) -> Bool {
    !isLoggedIn && displayName.isEmpty
}

/// 留言 pill 預設**登入**閘（純函式，與容器 `onComment` closure 共用一份；rb-ios-live-comment-login-gate，
/// 方案 A）：該場直播 `guest_comment == 0` → `chatEnabled == false`（留言 pill 只在 LIVE 出現，故
/// `!chatEnabled ⟺ guest_comment==0`）且使用者**未登入** → 回 `true`，容器先本地呈現「請先登入」modal
/// （`AuthGateModalView(.commentSend)`），MUST NOT 開 composer / 跳暱稱 modal。已登入者一律 `false`
/// （`guest_comment` 只閘訪客）。**登入閘 MUST 優先於暱稱閘**——非登入不可留言的訪客不該先被叫去設一個
/// 用不到的暱稱。host 自訂 `config.onComment` 時 MUST NOT 經此函式（完全接管、不套 gating）。
func liveCommentRequiresLogin(isLoggedIn: Bool, chatEnabled: Bool) -> Bool {
    !isLoggedIn && !chatEnabled
}

/// 訂閱鈕預設**登入**閘（純函式，rb-ios-subscribe-login-gate）：使用者**未登入** → 回 `true`，容器先本地
/// 呈現「請先登入」modal（`AuthGateModalView(.subscribe)`），MUST NOT `toggleSubscribe()`；已登入 → 回
/// `false`，直接 `toggleSubscribe()`（→ core 訂閱 + `SUBSCRIBE_CHANGED`）。訂閱要登入，故**只看登入狀態、
/// 不看 chatEnabled**（與留言閘不同——留言可開放訪客，訂閱不行）。host 自訂訂閱流程時 MUST NOT 經此函式。
func subscribeRequiresLogin(isLoggedIn: Bool) -> Bool {
    !isLoggedIn
}

/// 「加入活動」抽獎 CTA 的三層閘決策（rb-ios-event-join-gate）。加入活動送出的本質**就是一則公開留言**
/// （core `requestEventJoin` → `performSendChat`），故套與留言送出**一致**的閘，且 **MUST** 共用留言
/// pill 的**同一組純函式**（`liveCommentRequiresLogin` / `liveCommentRequiresNickname`）——決策**不複製
/// 條件**、一律委派，讓兩入口永不分歧（比照 `nickname-login-gate`「兩入口用同一 predicate」原則）。
/// 優先序同 `onComment`：①**登入閘優先**（訪客 + 該場 `guest_comment==0` ⟺ `!chatEnabled`）→ `.login`；
/// ②否則暱稱閘（未設名訪客）→ `.nickname`；③否則 `.proceed`。Pure（無副作用）→ 可脫離 SwiftUI 單元測試。
enum EventJoinGateDecision: Equatable {
    /// 訪客且該場留言需登入（`!isLoggedIn && !chatEnabled`）→ 先請登入，MUST NOT join / markJoined。
    case login
    /// 未設名訪客（`!isLoggedIn && displayName.isEmpty`，`chatEnabled==true`）→ 先設定暱稱、記 pending
    /// join，MUST NOT join；設名成功後接續完成該次 join。
    case nickname
    /// 已登入 / 已設名 → 直接 join。
    case proceed
}

func eventJoinGateDecision(isLoggedIn: Bool, chatEnabled: Bool, displayName: String) -> EventJoinGateDecision {
    if liveCommentRequiresLogin(isLoggedIn: isLoggedIn, chatEnabled: chatEnabled) { return .login }
    if liveCommentRequiresNickname(isLoggedIn: isLoggedIn, displayName: displayName) { return .nickname }
    return .proceed
}

/// 套用「加入活動」三層閘（rb-ios-event-join-gate）：跑 `eventJoinGateDecision`，依決策執行對應副作用
/// （`presentLogin` / `presentNickname` 皆以參數注入 → 本函式為純控制流、可用 capturing spy 單元測試，
/// 無需 SwiftUI / template / controller）。回傳是否**已攔截**（`true` → 呼叫端 MUST NOT forward join 到
/// template）。`.nickname` 時把該次 `(eid, keyword)` 交給 `presentNickname` 記為 pending join。
func applyEventJoinGate(
    isLoggedIn: Bool, chatEnabled: Bool, displayName: String,
    eid: Int, keyword: String,
    presentLogin: () -> Void,
    presentNickname: (_ eid: Int, _ keyword: String) -> Void
) -> Bool {
    switch eventJoinGateDecision(isLoggedIn: isLoggedIn, chatEnabled: chatEnabled, displayName: displayName) {
    case .login:
        presentLogin()
        return true
    case .nickname:
        presentNickname(eid, keyword)
        return true
    case .proceed:
        return false
    }
}

/// 設定暱稱送出後接續 pending 的「加入活動」（rb-ios-event-join-gate）：若存在暱稱閘記下的 pending join
/// 意圖，透過注入的 `forwardJoin` **恰送一次**（呼叫端以 bypass-gate 的 forward 實作），回傳是否有
/// forward。Pure（副作用注入）→ 可用 spy 單測「有 pending → 接續一次」「無 pending → 不送」。
@discardableResult
func completePendingEventJoin(
    pending: (eid: Int, keyword: String)?,
    forwardJoin: (_ eid: Int, _ keyword: String) -> Void
) -> Bool {
    guard let pending = pending else { return false }
    forwardJoin(pending.eid, pending.keyword)
    return true
}

/// The two distinguishable ways a `setGuestNicknameVerified` submit can fail
/// (rb-ios-nickname-taken-inline-error) — mirrors core's own three-state design (success /
/// `.guestNameTaken` / any other `LBError`), collapsed to the two FAILURE branches here because
/// the success branch has no error to classify. Kept as an explicit enum (rather than going
/// straight to a message string) so a later Android / RN / Flutter parity change has an unambiguous
/// concept to mirror, independent of this platform's exact copy.
enum NicknameSubmitFailure: Equatable {
    /// `LBError.guestNameTaken` — another guest/user already holds this name in this video's chat
    /// namespace. The guest should pick a DIFFERENT name.
    case taken
    /// Any other thrown error (network / server failures) — validation could not complete. The
    /// guest can retry the SAME name.
    case retryable
}

/// Pure classification of a `setGuestNicknameVerified` failure (only ever called from a `catch`
/// block, so `error` is never a "no failure" case). `LBError.guestNameTaken` → `.taken`; anything
/// else → `.retryable`. No SwiftUI / player / controller dependency → unit-testable with bare
/// `LBError` values.
func nicknameSubmitFailure(for error: Error) -> NicknameSubmitFailure {
    if case LBError.guestNameTaken = error { return .taken }
    return .retryable
}

/// Pure copy mapping (rb-ios-nickname-taken-inline-error): the fixed `GuestNameEditModalView`
/// error text a submit failure should show, keyed off `nicknameSubmitFailure`. Kept separate from
/// the classification above so a test can assert "which bucket" and "which string" independently.
func nicknameSubmitErrorMessage(for error: Error) -> String {
    switch nicknameSubmitFailure(for: error) {
    case .taken:     return GuestNameEditModalView.takenErrorText
    case .retryable: return GuestNameEditModalView.retryableErrorText
    }
}

/// Raised when the verified set cannot even be attempted because the player it needs is already
/// gone (`[weak player]` resolved to nil between the tap and the `Task` body). Classified
/// `.retryable` by `nicknameSubmitFailure` (it is NOT "the name is taken"), though in practice the
/// presentation-generation gate usually discards the continuation first — a deallocated player means
/// the whole overlay is going away. Internal: never surfaced as a distinct user-facing case.
struct NicknameSubmitUnavailableError: Error {}

/// Build the drop-in's 設定暱稱 送出 handler (rb-ios-nickname-taken-inline-error).
///
/// Factored out of `makeOverlayContext` as a SEAM with every side effect injected, so the whole
/// submit lifecycle — "locks in-flight synchronously", "stale generations are abandoned", "success
/// vs. taken vs. retryable branch" — is unit-testable WITHOUT a real `LivebuyPlayerViewController`
/// (`public final` in the core layer this change MUST NOT modify, and instantiating it repeatedly in
/// a test host is a known hang). Mirrors this file's existing "副作用注入 → 可用 spy 單元測試"
/// pattern (`applyEventJoinGate` / `completePendingEventJoin`).
///
/// - `beginSubmit`: called SYNCHRONOUSLY on tap (before any `await`), so the CTA locks immediately
///   rather than after the first suspension point. Returns the presentation generation to stamp.
/// - `verify`: the core round-trip (`player.setGuestNicknameVerified(name)`).
/// - `isCurrentGeneration`: the staleness gate. When it returns `false` the continuation is
///   abandoned ENTIRELY — no dismiss, no failure message, no pendingJoin consumption, no composer.
/// - `onVerified` / `onFailure`: the success / failure continuations, both run on the main actor.
func makeNicknameSubmitHandler(
    beginSubmit: @escaping () -> Int,
    verify: @escaping (String) async throws -> Void,
    isCurrentGeneration: @escaping (Int) -> Bool,
    onVerified: @escaping () -> Void,
    onFailure: @escaping (String) -> Void
) -> (String) -> Void {
    return { name in
        let generation = beginSubmit()
        Task {
            do {
                try await verify(name)
                await MainActor.run {
                    // Stale continuation (modal was dismissed / re-presented while this was in
                    // flight) → abandon everything. MUST come before ANY state mutation.
                    guard isCurrentGeneration(generation) else { return }
                    onVerified()
                }
            } catch {
                let message = nicknameSubmitErrorMessage(for: error)
                await MainActor.run {
                    guard isCurrentGeneration(generation) else { return }
                    onFailure(message)
                }
            }
        }
    }
}

/// 組商品分享連結（issue 6）：在 `base`（= `channel.share_url`）後加上商品介紹時間 `t=<beginTime>`（秒）。
/// Pure（無副作用）所以容器的分享預設與單元測共用一份實作。
/// - `base` 為空 → 回 `""`（呼叫端退回 channel-level `performShare()`）。
/// - `beginTime` 為 nil 或負 → 回 `base`（不加 `?t=`）。
/// - `base` 已含 query（`?`）→ 用 `&` 串接，否則 `?`。
func productShareURLString(base: String, beginTime: Int?) -> String {
    guard !base.isEmpty else { return "" }
    guard let t = beginTime, t >= 0 else { return base }
    let sep = base.contains("?") ? "&" : "?"
    return "\(base)\(sep)t=\(t)"
}

/// 「現正直播」pill 的**有效 shopId** 解析（`ios-live-now-pill-auto-shopid-turnkey`）。Pure（無副作用），
/// 兩個建構 `LiveNowPollController` 的呼叫點（`LivebuyPlayer.swift` 內真正啟動輪詢的建構點，與
/// `coordinator.liveNowController` 意外為 `nil` 時的防禦性 fallback 建構點）都呼叫這同一份實作，
/// 避免兩處分歧。
/// - `showsLiveNowPill == false` → 恆 `nil`（poller 的 `start()` 為永久 no-op，零額外 API call，
///   鈕永不出現），無論 `explicitShopId` 是否設定。
/// - `showsLiveNowPill == true`（預設）→ `explicitShopId ?? configuredShopId`：host 明確覆寫的
///   `shopId` 優先；未覆寫時 fallback 到 `configuredShopId`（呼叫端傳入
///   `LivebuySDK.currentShopId()`，即 `configure(shopId:)` 最後一次呼叫時設定的值，`configure()`
///   尚未完成時為 `nil`）。
func resolvedLiveNowShopId(showsLiveNowPill: Bool, explicitShopId: String?, configuredShopId: String?) -> String? {
    guard showsLiveNowPill else { return nil }
    return explicitShopId ?? configuredShopId
}

/// Turnkey drop-in player. Builds a `LivebuyPlayerViewController`, attaches the Default
/// template, composes all reference-ui surfaces into ONE hosting controller, wires each
/// seam to `config` (defaults where unset), `load`s, and wraps in a nav controller (bar
/// hidden) so a host can push a PDP from a product-tap callback.
public struct LivebuyPlayer: UIViewControllerRepresentable {

    let videoId: String
    var config: LivebuyPlayerConfig

    public init(videoId: String, config: LivebuyPlayerConfig = LivebuyPlayerConfig()) {
        self.videoId = videoId
        self.config = config
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIViewController(context: Context) -> UINavigationController {
        let coordinator = context.coordinator
        let player = makePlayer(coordinator: coordinator)

        if let template = LivebuyUI.playerTemplate(for: player) {
            let theme = resolveTheme()
            buildModels(template: template, coordinator: coordinator)
            // Decouple seam (D-decouple): build the overlay inputs, then let the resolved
            // `ReferenceUIDesign` (default `MinimalDesign`) compose the pixels. The container
            // never instantiates a concrete surface type itself.
            let context = makeOverlayContext(player: player, template: template,
                                             theme: theme, coordinator: coordinator)
            // rb-ios-subscribe-favorite-visibility-toggle: inject the two host-configurable
            // visibility gates via Environment (see `LivebuyPlayerConfig.showSubscribe` /
            // `.showFavorite` doc comments for why Environment rather than a model field —
            // this change's file scope excludes `PlayerShellModel.swift` / `PlayerShellView.swift`
            // / `ProductSheetsModel.swift` / `ProductSheetsOverlayView.swift`). Applied at the
            // SAME overlay root `PowerProfileMotionEnvironment` already injects
            // `continuousAnimationGate` from, so it reaches every descendant surface
            // (`PlayerHeaderBarView`'s avatar badge, `ProductDetailSheetView`'s inline favorite
            // button) regardless of how many composition layers sit in between.
            let overlay = resolveDesign().playerOverlay(context)
                .environment(\.lbShowSubscribe, config.showSubscribe)
                .environment(\.lbShowFavorite, config.showFavorite)
            // Wrap the overlay so its continuous decorative animations (win-entry pulse ring,
            // long-title marquee) throttle with the device's thermal power profile + Reduce
            // Motion (ios-power-profile-animation-throttle-reference-ui). The wrapper owns a
            // `PowerProfileMotionGate` (`@StateObject`, one instance) that pulls
            // `LivebuySDK.currentPowerProfile` at attach and subscribes to `POWER_PROFILE_CHANGED`
            // via `player.addEventListener` (aux, coexists with the host's primary listener),
            // injecting the resolved gate into the SwiftUI environment. Purely additive: the
            // leaf views default to a neutral "animate" gate when unwrapped (snapshot fixtures).
            let throttled = AnyView(
                PowerProfileMotionEnvironment(player: player) { overlay }
            )
            attachOverlay(throttled, to: player, coordinator: coordinator)
        }

        return startPlayback(player: player, coordinator: coordinator)
    }

    /// SwiftUI re-rendered the representable with a (possibly) different video id. Compare
    /// against the COVER's last id — not `currentVideoId` — so a host-driven re-render never
    /// clobbers an in-place switch the viewer made via hot-pick / watch-next / swipe. Reload
    /// in place; the overlay models re-publish on `load` (the proven onPickHot pattern).
    public func updateUIViewController(_ vc: UINavigationController, context: Context) {
        updatePlayer(coordinator: context.coordinator)
    }

    /// The cover-guard + in-place reload extracted out of `updateUIViewController(_:context:)` so
    /// it is directly testable without a real SwiftUI `Context`
    /// (`UIViewControllerRepresentableContext` has no public initializer) — same technique this
    /// file already uses for `dismantleUIViewController`, whose SwiftUI protocol requirement
    /// takes `Coordinator` directly. Pure extraction, zero behavior change (design D2).
    ///
    /// Deliberately calls `player.load(videoId:)` WITHOUT `startAt` — `initialSeekSeconds` is a
    /// one-shot intent for the container's FIRST build only (`startPlayback`), never for a
    /// host-driven in-place switch (rb-ios-player-initial-seek).
    func updatePlayer(coordinator: Coordinator) {
        guard let player = coordinator.player,
              coordinator.coverVideoId != videoId else { return }
        coordinator.coverVideoId = videoId
        coordinator.currentVideoId = videoId
        player.load(videoId: videoId)
    }

    /// SwiftUI is about to permanently remove this representable's backing `UINavigationController`
    /// from the view hierarchy (a `.sheet`/`if`/`ForEach` membership toggled off, a parent was
    /// popped, etc.) — the ONE guaranteed-fire hook, unlike any individual `onCloseRequest` /
    /// `onDismiss` closure, which only runs for the SPECIFIC user gesture it is wired to and can be
    /// skipped entirely by a caller that forgot to forward it (this is exactly what happened with
    /// `LivebuyPlayerPresenter`'s collapsible-player dismiss paths — `composedConfig.onDismiss` /
    /// the floating card's `onClose` — which only reset presenter-local state and never called
    /// `unload()` / `dismiss()`, leaking PollManager / VideoStatePollManager / the sold-out scanner
    /// / the EndScreen countdown / the active playback engine — ios-refui-player-teardown-release-fix).
    ///
    /// Calls the bound player's `unload()` to release those resources. `LivebuyPlayerPresenter`
    /// needs NO changes for this fix to reach it: its `playerLayer` already conditionally renders
    /// `LivebuyPlayer` (`if let v = video { ... }`), so a dismiss (`video = nil`) removes this
    /// representable from the tree and SwiftUI calls this hook automatically.
    ///
    /// `unload()` is idempotent (ios-player-unload-idempotent-core), so this is safe even when a
    /// close path already unloaded explicitly earlier in the same session (e.g. `onCloseRequest`'s
    /// default swipe-to-close branch, which calls `unload()` at gesture time — potentially well
    /// before the host actually removes the view) — the second call is a no-op, no duplicate
    /// `VIDEO_STATE_CHANGE` / moment-state publish reaches the host.
    public static func dismantleUIViewController(_ uiViewController: UINavigationController, coordinator: Coordinator) {
        // Remove the app-lifecycle observers + aux PiP listener FIRST (while the player is still
        // alive so the aux listener detaches cleanly), then release playback resources. Idempotent
        // with the Coordinator's `deinit` (ios-refui-player-foreground-resume).
        coordinator.teardownLifecycleObservers()
        coordinator.player?.unload()
    }

    // MARK: - Compose helpers (D-6: each ≤ 40 lines; side effects injected via params)

    /// New core VC + optional listener + force `viewDidLoad` (so core's `onInstantiate`
    /// fires → LivebuyUI attaches the template). Also ensures PiP is armed (task 4.1) and
    /// connects core's auto-PiP entry to backgrounding (task 4.1; honest boundary in 4.2/4.3).
    private func makePlayer(coordinator: Coordinator) -> LivebuyPlayerViewController {
        let player = LivebuyPlayerViewController()
        if let listener = config.eventListener {
            player.setEventListener(listener)
        }
        // OS PiP (D-4): the container ARMS auto-PiP (core's PiPManager already sets
        // `canStartPictureInPictureAutomaticallyFromInline = true`). It also forwards the
        // genuine background transition to core's existing `requestAutoPiP()`.
        // It CANNOT set the host app target's Background Modes (Audio / Picture in Picture)
        // capability — that is the host's Xcode project / Info.plist. When the capability is
        // absent (`isPiPPossible == false`) core falls back (`auto_pip_fallback` metric +
        // pause); the container does not crash and does not fake success.
        //
        // `armAutoPiP` ALSO wires the PAIRED `willEnterForeground` resume
        // (ios-refui-player-foreground-resume): the fallback pause above had NO corresponding
        // resume, so the video stayed frozen on the paused frame on return (esp. live, which is
        // always meant to be at the live edge). `armAutoPiP` now un-freezes it on foreground,
        // reaching iOS parity with Android `PauseOnBackground`. See `armAutoPiP` / the
        // `ForegroundResumeController` doc for the latch / PiP-gate / `play()`-not-back-to-live
        // rationale.
        player.enablePiP = true
        coordinator.armAutoPiP(for: player)
        // `.advance` + VOD／回放播完 + 無 next → 自動關閉 (rb-ios-vod-ended-no-next-close).
        wireVodEndedCloseGate(player: player, coordinator: coordinator)

        // FOURTH in-place switch path — core's SELF-DRIVEN VOD auto-advance
        // (rb-ios-collapsible-autoadvance-switch-sync). core fires `onDidAutoAdvance` ONLY on the
        // `.ended` auto-advance branch (`ios-vod-autoadvance-switched-item-core`), with the
        // auto-advanced-to `LBNavItem`. The other three switch paths (swipe `onDidSwitchVideo` seam
        // in `buildModels`, hot-pick, watch-next) fire `onVideoSwitchedItem` themselves; this fourth
        // is core-internal and bypasses them. `applyAutoAdvanceSwitch` mirrors the swipe seam: it
        // PRE-SYNCs the cover-guard id to next BEFORE firing `config.onVideoSwitchedItem` (so
        // `updateUIViewController`'s cover-guard is a no-op → NO redundant reload; core already
        // loaded next), and GATES on `onVideoSwitchedItem` being set (a direct `LivebuyPlayer` host
        // without it must not pre-sync/fire — see `applyAutoAdvanceSwitch`). The presenter's
        // `onVideoSwitchedItem` latches `isInternalSwitch` → the minimized floating card does NOT
        // reopen full-screen. `[weak coordinator]` breaks the retain cycle.
        player.onDidAutoAdvance = { [weak coordinator] navItem in
            applyAutoAdvanceSwitch(navItem, coordinator: coordinator,
                                   onVideoSwitchedItem: config.onVideoSwitchedItem)
        }

        // Force loadView/viewDidLoad so the core fires `onInstantiate` → LivebuyUI attaches
        // the DefaultPlayerTemplate that `makeUIViewController` reads next.
        _ = player.view
        return player
    }

    /// Arm the `VodEndedCloseGate` (rb-ios-vod-ended-no-next-close) on `coordinator` for `player`.
    /// The close goes through `resolvedPlayerDismiss(onDismiss: config.onDismiss, ...)` — the SAME
    /// dismiss resolution the moment `onDismiss` / `onCancel` seams use (no new close path).
    /// `behavior` reads the global core preference (`Livebuy.shared?.vodEndBehavior`, default
    /// `.loop` when unconfigured → never closes). `internal` with injectable `behavior` /
    /// `scheduler` so a test can drive it without a real wait or global SDK state.
    func wireVodEndedCloseGate(
        player: LivebuyPlayerViewController,
        coordinator: Coordinator,
        behavior: @escaping () -> LBVodEndBehavior = { Livebuy.shared?.vodEndBehavior ?? .loop },
        scheduler: @escaping VodEndedCloseScheduler = defaultVodEndedCloseScheduler
    ) {
        let onDismiss = config.onDismiss
        coordinator.armVodEndedClose(for: player, behavior: behavior, scheduler: scheduler) { p in
            resolvedPlayerDismiss(onDismiss: onDismiss, player: p)
        }
    }

    /// host options > `sdkConfig.theme` > minimal palette (existing resolver). No host
    /// options surface yet → nil (sdkConfig / minimal).
    private func resolveTheme() -> ReferenceUITheme {
        ReferenceUIThemeResolver.resolve(
            coreTheme: (try? Livebuy.sdkConfig())?.theme,
            hostOptions: nil)
    }

    /// The design composing the overlay surfaces. Mirrors `resolveTheme()`'s resolution slot:
    /// today it returns the host-set `config.design` (default `MinimalDesign`); backend
    /// `sdkConfig.design` resolution is a follow-up change (`backend-selectable-design.md`).
    private func resolveDesign() -> ReferenceUIDesign {
        config.design
    }

    /// Build the four turnkey overlay models (TK-4), all bound to the SAME attached template
    /// so a reference-ui tap → template perform-method → core → the not-intercepted default
    /// flow publishes back into these snapshots. Plus the on-demand chat composer controller.
    private func buildModels(template: DefaultPlayerTemplate, coordinator: Coordinator) {
        coordinator.model = PlayerShellModel(template: template)
        // VTT subtitle pipeline (rb-ios-subtitle-vtt-caption-display): a SECOND independent
        // observer on the SAME template `PlayerShellModel`'s own live init just registered one
        // on (`template.addObserver` is a multi-subscriber registry — "registering one NEVER
        // clobbers another", per its doc comment — unlike `LivebuyPlayerViewController
        // .onChannelRefresh` / `.onMomentStateChange`, both single-owner closures ALREADY
        // claimed by `TemplateAttachment.swift` for the template's own channel/moment-state
        // ingestion; reassigning either here would silently break that). Fires on every
        // moment/chrome state change (not just a genuine channel switch), so
        // `refreshSubtitleCuesIfChannelChanged` de-dupes on `channel.id`.
        coordinator.subtitleObserverToken = template.addObserver { [weak coordinator] in
            refreshSubtitleCuesIfChannelChanged(coordinator: coordinator)
        }
        coordinator.subtitleObserverTemplate = template
        // Host-config viewer-count visibility gate (rb-ios-hide-viewer-count-config): a per-shell
        // constant, set once here from `config.showViewerCount` (not template-derived).
        coordinator.model?.showViewerCount = config.showViewerCount
        // Backend / merchant title-marquee capability gate (rb-ios-video-title-scroll): likewise a
        // per-shell constant, set once here from `config.titleScroll` (not template-derived).
        coordinator.model?.titleScroll = config.titleScroll
        // Top-right button icon mode (rb-ios-player-direct-close-button): resolves
        // `config.enableDirectCloseButton` against the global `Livebuy.shared
        // ?.enableDirectCloseButton` preference (`player-direct-close-button-core`) via the SAME
        // pure function `LivebuyPlayerPresenter.composedConfig` uses to decide the ACTUAL
        // `onMinimize` behavior, so "which icon is drawn" and "what tapping it does" never
        // disagree for a given `LivebuyPlayerConfig`.
        coordinator.model?.showCloseIcon = resolvedEnableDirectCloseButton(
            configValue: config.enableDirectCloseButton,
            globalValue: Livebuy.shared?.enableDirectCloseButton ?? false)
        // Swipe-navigation in-place switch → report `onVideoSwitched` (swipe-video-switched-notify),
        // parity with the onWatchNext / onPickHot paths so a host-bound video mirror (the minimized
        // floating preview card's `video`) tracks the shown video after a swipe. Update cover AND
        // current id: when the host re-renders with the new bound `videoId`, `updateUIViewController`'s
        // cover-guard (`coverVideoId != videoId`) then no-ops → no redundant reload (the swipe already
        // loaded via the template forwarder; we MUST NOT load again here). `[weak coordinator]` breaks
        // the coordinator → model → closure → coordinator retain cycle.
        coordinator.model?.onDidSwitchVideo = { [weak coordinator] id in
            coordinator?.currentVideoId = id
            coordinator?.coverVideoId = id
            config.onVideoSwitched?(id)
            // Report the SWITCHED video as a full item carrying its REAL cover / title so a bound
            // floating preview shows the right thumbnail. The swipe target IS the current channel's
            // `next.first` / `prev.first` (resolved by id); empty cover only if it isn't found.
            config.onVideoSwitchedItem?(coordinator?.switchedItemForSwipe(id: id)
                ?? switchedVideoItem(id: id, cover: "", title: "", duration: 0, liveStatus: 1))
        }
        // Authoritative live-status mirror (rb-ios-floating-card-live-status-sync): forwards
        // `PlayerShellModel`'s edge-triggered, channel-load-driven signal — DISTINCT from the
        // switch-time `liveStatus` guess carried by `onVideoSwitchedItem` above, which never
        // self-corrects once fired.
        coordinator.model?.onLiveStatusChange = { live in config.onLiveStatusChange?(live) }
        coordinator.productModel = ProductSheetsModel(template: template)
        // Backend / merchant remaining-stock-caption gate (rb-ios-show-stock-caption-toggle):
        // likewise a per-shell constant, set once here from `config.showStock` (not template-derived).
        coordinator.productModel?.showStock = config.showStock
        coordinator.feedModel = FeedWinModel(template: template)
        coordinator.moderationModel = ModerationModel(template: template)
        coordinator.momentsModel = MomentsModel(template: template)
        coordinator.composerController = ChatComposerController()
        coordinator.nicknameController = NicknamePromptController()
        coordinator.loginController = LoginPromptController()

        // 「現正直播」右緣半藥丸鈕 (rb-ios-live-now-pill / ios-live-now-pill-auto-shopid-turnkey)：
        // 一次性建立 poller。有效 shopId 經 `resolvedLiveNowShopId` 解析：`config.showsLiveNowPill
        // == false` → 恆 nil（`start()` 內部永遠是 no-op，鈕永不出現、零額外 API call）；
        // `showsLiveNowPill == true`（預設）→ `config.shopId` 明確覆寫優先，未覆寫時 fallback 到
        // `LivebuySDK.currentShopId()`（configure 時設定的 shop，turnkey 自動接線、host 免手動
        // 傳 shopId）。`start()` 立即起輪詢——與 `armAutoPiP` 等其他一次性生命週期接線同一慣例，
        // `stop()` 於 `teardownLifecycleObservers()` 對稱釋放。
        let effectiveLiveNowShopId = resolvedLiveNowShopId(
            showsLiveNowPill: config.showsLiveNowPill,
            explicitShopId: config.shopId,
            configuredShopId: Livebuy.currentShopId())
        let liveNowController = LiveNowPollController(shopId: effectiveLiveNowShopId)
        coordinator.liveNowController = liveNowController
        liveNowController.start()

        // rb-ios-event-join-gate:「加入活動」抽獎 CTA 套與留言送出一致的三層閘（登入 → 暱稱 → 放行），
        // 共用同一組純函式故永不分歧。CTA tap → `FeedWinModel.joinEvent` 先問此注入 gate：登入閘 →
        // present login、不 join / 不 markJoined；暱稱閘 → present 設定暱稱 modal 並記住這次 pending
        // join（eid/keyword）、不 join；放行 → 回 false 讓 `FeedWinModel` forward 到 template。訊號取自
        // 既有 `shellModel` 鏡像（isLoggedIn / chatEnabled / displayName）。`[weak coordinator]` 破 retain
        // cycle（coordinator → feedModel → gate closure → weak coordinator）。demo / snapshot 不經此路徑
        // （直接建構的 FeedWinModel `joinEventGate == nil`）→ baseline byte-identical。
        coordinator.feedModel?.joinEventGate = { [weak coordinator] eid, keyword in
            guard let coordinator = coordinator,
                  let shellModel = coordinator.model,
                  let nicknameController = coordinator.nicknameController,
                  let loginController = coordinator.loginController else { return false }
            return applyEventJoinGate(
                isLoggedIn: shellModel.isLoggedIn,
                chatEnabled: shellModel.chatEnabled,
                displayName: shellModel.displayName,
                eid: eid, keyword: keyword,
                presentLogin: { loginController.present() },
                presentNickname: { e, k in nicknameController.present(pendingJoin: e, keyword: k) })
        }
    }

    /// Single overlay hierarchy attached as ONE child hosting controller (R1). The merged
    /// hosting view swallowing UIKit-level touches is harmless: the player VC below is
    /// headless (video layer only, no touchable UIKit UI). The overlay arrives type-erased
    /// (`AnyView`) from `design.playerOverlay(...)` — the container does not know the concrete
    /// surface type.
    private func attachOverlay(_ root: AnyView,
                               to player: LivebuyPlayerViewController,
                               coordinator: Coordinator) {
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        player.addChild(host)
        player.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: player.view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: player.view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: player.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: player.view.trailingAnchor),
        ])
        host.didMove(toParent: player)
        coordinator.overlayHost = host
    }

    /// Seed coordinator state, load the cover video, wrap in a nav controller (bar hidden).
    ///
    /// `internal` (not `private`) so `LivebuyPlayerInitialSeekTests` can call it directly with a
    /// real `LivebuyPlayerViewController` + `Coordinator()` — `startPlayback` needs no SwiftUI
    /// `Context`, so this is a pure access-level widening with zero behavior change (design D2).
    func startPlayback(player: LivebuyPlayerViewController,
                       coordinator: Coordinator) -> UINavigationController {
        coordinator.player = player
        coordinator.coverVideoId = videoId
        coordinator.currentVideoId = videoId
        // rb-ios-player-initial-seek: forward the one-shot initial seek intent ONLY here — the
        // container's FIRST build. Every other `load(videoId:...)` call site in this file (in-place
        // switches) deliberately omits `startAt` — see `LivebuyPlayerConfig.initialSeekSeconds`.
        player.load(videoId: videoId, startAt: config.initialSeekSeconds)

        let nav = LBPlayerNavigationController(rootViewController: player)
        nav.setNavigationBarHidden(true, animated: false)
        return nav
    }

    /// 預設商品分享（issue 6）：以 `shareUrl` + `?t=beginTime` present 系統 `UIActivityViewController`。
    /// `shareUrl` 為空 → 退回 core `performShare()`（channel-level 分享事件，由 host listener 處理）。
    /// 從 player VC 最上層呈現（drawer 為 in-shell SheetKit overlay、非 presented VC，故不衝突）。
    static func presentProductShare(from player: LivebuyPlayerViewController,
                                    shareUrl: String,
                                    product: LBProduct) {
        let urlString = productShareURLString(base: shareUrl, beginTime: product.beginTime)
        guard !urlString.isEmpty else { player.performShare(); return }

        let items: [Any] = URL(string: urlString).map { [$0] } ?? [urlString]
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // iPad popover 需 anchor（避免 crash）：錨在播放區底部中央。
        if let pop = activity.popoverPresentationController {
            pop.sourceView = player.view
            pop.sourceRect = CGRect(x: player.view.bounds.midX,
                                    y: player.view.bounds.maxY - 80, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        let presenter = player.presentedViewController ?? player
        presenter.present(activity, animated: true)
    }

    /// 預設頻道分享（dropin-player-default-share-sheet, B 案）：當頻道 / footer 分享的
    /// `VIDEO_SHARE_REQUEST` **未被 host 攔截**（`performShare()` 回 `false`）時，以 `shareUrl`
    /// （= `channel.share_url`，頻道級**不**加 `?t=`——那是商品介紹時間，僅商品分享有意義）present
    /// 系統 `UIActivityViewController`。`shareUrl` 空 → no-op（不開空 sheet；事件已派發、host 自決）。
    /// iPad popover anchor 在播放區底部中央（避免 crash），呈現樣板對齊 `presentProductShare`。
    static func presentChannelShare(from player: LivebuyPlayerViewController, shareUrl: String) {
        guard !shareUrl.isEmpty else { return }

        let items: [Any] = URL(string: shareUrl).map { [$0] } ?? [shareUrl]
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = player.view
            pop.sourceRect = CGRect(x: player.view.bounds.midX,
                                    y: player.view.bounds.maxY - 80, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        let presenter = player.presentedViewController ?? player
        presenter.present(activity, animated: true)
    }

    /// Wire every seam to `config.onX ?? default` and bundle them into a `PlayerOverlayContext`
    /// (the inputs `design.playerOverlay(...)` composes; for `MinimalDesign` that is the same
    /// `PlayerOverlayRootView` ZStack as before).
    ///
    /// NOTE (unit-test-discipline): this exceeds the ≤40-line guideline — it is a FLAT
    /// list of seam forwards (cyclomatic complexity ~1; each closure is `config.onX ??
    /// default`). It is kept as one cohesive helper deliberately: the seam forwards cannot
    /// be fake-tested (R4: `LivebuyPlayerViewController` / `DefaultPlayerTemplate` are
    /// `public final` in layers this change MUST NOT modify), so byte-faithfulness to the
    /// proven Example wiring is the correctness guarantee. Splitting it would only scatter
    /// that faithfulness across more surfaces.
    /// `internal` (not `private`) so a test can assert the product-tap wiring end-to-end
    /// (rb-ios-pinned-intro-card-product-tap-config).
    func makeOverlayContext(player: LivebuyPlayerViewController,
                            template: DefaultPlayerTemplate,
                            theme: ReferenceUITheme,
                            coordinator: Coordinator) -> PlayerOverlayContext {
        let composerController = coordinator.composerController ?? ChatComposerController()
        let nicknameController = coordinator.nicknameController ?? NicknamePromptController()
        let loginController = coordinator.loginController ?? LoginPromptController()
        let shellModel = coordinator.model!
        let productModel = coordinator.productModel!
        let momentsModel = coordinator.momentsModel!
        let feedModel = coordinator.feedModel!

        // Vertical swipe-to-switch-video: the drop-in NO LONGER injects a host-feed override
        // (`swipeFeed` removed — rb-ios-swipe-always-channel-adjacency). With `onSwipeUp` /
        // `onSwipeDown` left nil, `PlayerShellView` drives the swipe via its built-in
        // channel-adjacency fallback (`navigateToNext()` / `navigateToPrev()`, reading the
        // backend `/sdk/video` `prev` / `next`) and raises `onCloseRequest` at the backend
        // head / tail (swipe-nav-close-on-empty). The host-override seam is retained for hosts
        // wiring `PlayerShellView` directly; the turnkey container just never uses it.

        // Shared dismiss resolution (rb-ios-endscreen-live-empty-state): host's
        // `config.onDismiss` override, else the raw `player.dismiss(animated:)` UIKit
        // dismiss. Factored out so `onCancel`'s "also close the session" behavior below
        // reuses the EXACT SAME resolution `onDismiss` uses, instead of re-deriving it —
        // the two MUST always agree on what "close" means for a given `LivebuyPlayerConfig`
        // (bare `LivebuyPlayer` vs. `LivebuyPlayerPresenter`'s `composedConfig.onDismiss`
        // override, which routes to `closeSession()`).
        // Body lives in `resolvedPlayerDismiss` (VodEndedCloseGate.swift) so the
        // `VodEndedCloseGate` close (rb-ios-vod-ended-no-next-close) shares this exact exit.
        let resolvedDismiss: (LivebuyPlayerViewController) -> Void = { p in
            resolvedPlayerDismiss(onDismiss: config.onDismiss, player: p)
        }

        // ONE product-tap resolution for every product entry point
        // (rb-ios-pinned-intro-card-product-tap-config): the product-list rows (via the design's
        // `onProductTap`) AND the shell's own pinned / now-introducing cards (via
        // `shellModel.onProductTapRoute`) — so `config.onProductTap` takes over all of them.
        let onProductTapOverride = config.onProductTap
        let productTap: (LBProduct) -> Void = { [weak player] product in
            guard let player = player else { return }
            routeDropInProductTap(product, player: player, onProductTap: onProductTapOverride)
        }
        shellModel.onProductTapRoute = productTap

        return PlayerOverlayContext(
            shellModel: shellModel,
            productModel: productModel,
            feedModel: feedModel,
            momentsModel: momentsModel,
            composerController: composerController,
            nicknameController: nicknameController,
            loginController: loginController,
            // 「前往登入」CTA → host 的登入流程（reference-ui NEVER 自登入）。**轉發 optional**
            // （非包成恆非 nil 閉包）：host 未接 `config.onLogin` → nil 一路傳到 `AuthGateModalView`
            // → 不畫死按鈕（dropin-hide-unwired-affordances，design D2.5）。
            onRequestLogin: config.onLogin,
            theme: theme,
            paintsBackgroundPlaceholder: config.paintsBackgroundPlaceholder,
            showGestureHints: config.showGestureHints,
            onSwipeUp: nil,
            onSwipeDown: nil,
            // Swipe toward an EMPTY direction (no next / prev video) → close the player
            // (swipe-nav-close-on-empty #7). Prefer the host's `onDismiss` (host decides
            // dismiss / unload); fall back to core `unload()` when the host wired none.
            onCloseRequest: { [weak player] in
                guard let player = player else { return }
                if let custom = config.onDismiss { custom(player) } else { player.unload() }
            },
            // RETIRED (rb-ios-gesture-clean-mode-rewrite, further superseded by
            // `rb-ios-gesture-clean-mode-v2`): long-press no longer drives pause/resume — it
            // drives 2×-speed seeking on seekable content instead (`PlayerShellModel.seekBy(_:)`,
            // reference-ui-local, never reported out). This dead core `player.pause()` /
            // `player.play()` wiring stays removed. Every short tap now toggles the
            // reference-ui-local `cleanMode` instead (`handleVideoTap(zone:)`); VOD/replay
            // play/pause is reached via `PlaybackProgressBarView`'s expanded-state button, and
            // mute (LIVE or otherwise) via `PlayerHeaderBarView`'s clean-mode-only mute button —
            // see `onToggleMute` below for that forwarder's wiring.
            onHoldStart: nil,
            onHoldEnd: nil,
            // Minimize (R2): default forwards to core `player.minimize()` seam.
            onMinimize: config.onMinimize ?? { [weak player] in player?.minimize() },
            // Tap the video to unmute (REQ5c): default → bound template `toggleMute()`.
            onToggleMute: { [weak template] in
                guard let template = template else { return }
                if let custom = config.onToggleMute { custom(template) } else { template.toggleMute() }
            },
            // Rail「商品」→ present the product list (TK-4); a row tap → performProductTap →
            // the product-detail sheet auto-presents from the composed overlay.
            onOpenProductList: { [weak player, weak productModel] in
                guard let player = player, let productModel = productModel else { return }
                if let custom = config.onOpenProductList {
                    custom(player, productModel, theme)
                } else {
                    // Default: open the IN-SHELL product list drawer via the shared SheetKit
                    // `.lbBottomSheet` slide-up presenter (rb-ios-product-list-slide-sheet) —
                    // NOT a system `.pageSheet`. `ProductSheetsOverlayView` observes this flag
                    // and slides the drawer up (dim scrim + handle + drag-to-dismiss).
                    withAnimation { productModel.listPresented = true }
                }
            },
            onShowChatFeed: { config.onShowChatFeed?() },
            // LIVE「留言...」pill → 預設先判斷暱稱是否已設定（`shellModel.isLoggedIn`，鏡像自
            // `template.identityLabel`）：已設定 → 開 composer；未設定 → 先呈現 設定暱稱 modal，
            // 送出後再開 composer（`composeAfter: true`）。host 自訂 `config.onComment` 則完全接管、
            // 不套用 gating（rb-ios-live-nickname-modal-and-comment-gate 問題 2）。
            // 三層 gating（rb-ios-live-comment-login-gate，方案 A）：①登入閘優先——訪客且該場
            // `guest_comment==0`（`chatEnabled==false`）→ 先本地呈現「請先登入」modal；②否則暱稱閘——
            // 未設名訪客 → 設定暱稱 modal（送出後接 composer）；③否則開 composer。host 自訂 `config.onComment`
            // 完全接管、不套 gating。
            onComment: { [weak shellModel] in
                if let custom = config.onComment {
                    custom(composerController)
                } else if liveCommentRequiresLogin(isLoggedIn: shellModel?.isLoggedIn ?? false,
                                                   chatEnabled: shellModel?.chatEnabled ?? true) {
                    loginController.present()
                } else if liveCommentRequiresNickname(isLoggedIn: shellModel?.isLoggedIn ?? false,
                                                      displayName: shellModel?.displayName ?? "") {
                    nicknameController.present(composeAfter: true)
                } else {
                    composerController.open()
                }
            },
            // 訂閱鈕（header 頭像徽章 + info-panel 訂閱 pill 共用同一入口）→ **登入閘**
            // （rb-ios-subscribe-login-gate）：訪客（`subscribeRequiresLogin`）→ 先本地呈現
            // `AuthGateModalView(.subscribe)`（`present(triggerAction: .subscribe)`），MUST NOT
            // toggleSubscribe；已登入 → `shellModel.toggleSubscribe()`（→ core 訂閱 + `SUBSCRIBE_CHANGED`，
            // 行為零改）。訂閱只看登入狀態、不看 chatEnabled。`[weak shellModel]` 破 retain cycle。
            onSubscribe: { [weak shellModel] in
                if subscribeRequiresLogin(isLoggedIn: shellModel?.isLoggedIn ?? false) {
                    loginController.present(triggerAction: .subscribe)
                } else {
                    shellModel?.toggleSubscribe()
                }
            },
            // LIVE 底部 bar 暱稱按鈕 → 本地呈現 設定暱稱 modal（不走被 gating 的 core
            // requestGuestNameEdit；問題 1）。送出後不接 composer（`composeAfter: false`）。
            // **登入閘**（rb-ios-nickname-login-gate）：若該場直播留言需登入（訪客 + `guest_comment==0`
            // ⟺ `!chatEnabled`），點暱稱也比照留言先跳「請先登入」（`loginController.present()` →
            // `config.onLogin`），MUST NOT 開暱稱 modal——非登入不可留言的訪客不該先去設一個用不到的暱稱。
            // 與 `onComment` 共用同一純函式 `liveCommentRequiresLogin`，決策完全一致。
            onNickname: { [weak shellModel] in
                if liveCommentRequiresLogin(isLoggedIn: shellModel?.isLoggedIn ?? false,
                                            chatEnabled: shellModel?.chatEnabled ?? true) {
                    loginController.present()
                } else {
                    nicknameController.present(composeAfter: false)
                }
            },
            // 設定暱稱 modal 送出 → 以 `LivebuyPlayerViewController.setGuestNicknameVerified` **驗證式**
            // 設訪客留言暱稱（rb-ios-nickname-taken-inline-error，取代舊的 fire-and-forget
            // `Livebuy.setGuestNickname` —— 舊路徑「暱稱重複沒有出現錯誤，後續留言才會報錯」，本次改成
            // 送出當下就用該場直播的 checkName 驗證一次；仍**不**用 `setUser`：設名 ≠ 登入，避免誤觸
            // logged_in 事件 / PendingAuth 重放 / isGuest 翻 false，這點沿用 rb-ios-nickname-modal-use-
            // guest-nickname / set-guest-nickname-core 的既有決策不變）。
            //
            //   • 成功（不 throw）→ 沿用**既有**「讀 compose / pendingJoin → dismiss → 開 composer /
            //     續作 event-join」整段邏輯，只是包在驗證成功之後才跑（邏輯本身一個字不改）。
            //   • `LBError.guestNameTaken` → **不** dismiss：`nicknameController.failSubmit` 顯示
            //     「暱稱已存在」，使用者留在輸入框可直接修改重試。
            //   • 其他錯誤（網路等）→ 同樣**不** dismiss，顯示通用重試文案（`nicknameSubmitErrorMessage`
            //     依 `nicknameSubmitFailure` 分流，兩段判斷皆為純函式、皆有單元測試）。
            //
            // `beginSubmit()` 在起跑「當下」（Task 外、同步）就設 in-flight，讓 CTA 立刻鎖住 + 顯示
            // spinner，不必等第一個 await 排程；每個注入的閉包都 `[weak ...]`，跨 await 邊界不強留這些
            // 物件（比照 `DefaultPlayerTemplate.addToCart` 的 `Task { [weak self] in ... await
            // MainActor.run { [weak self] in ... } }` 既有慣例）。整段生命週期（含世代 gate）抽到
            // `makeNicknameSubmitHandler`，副作用全注入 → 無需真 player 即可單元測試。
            onNicknameSubmit: makeNicknameSubmitHandler(
                beginSubmit: { [weak nicknameController] in
                    // controller 已消失 → 回一個永不等於任何 generation 的哨兵，讓續作必然被 gate 掉。
                    nicknameController?.beginSubmit() ?? -1
                },
                verify: { [weak player] name in
                    guard let player = player else { throw NicknameSubmitUnavailableError() }
                    try await player.setGuestNicknameVerified(name)
                },
                isCurrentGeneration: { [weak nicknameController] generation in
                    nicknameController?.isCurrentGeneration(generation) ?? false
                },
                onVerified: { [weak nicknameController, weak composerController, weak feedModel] in
                    guard let nicknameController = nicknameController else { return }
                    let compose = nicknameController.composeAfterSubmit
                    // rb-ios-event-join-gate: 若這次設定暱稱是為了一個被暱稱閘擋下的 pending
                    // 「加入活動」，讀出該次 (eid, keyword)（**在 dismiss 前**，dismiss 會清
                    // pending）；驗證成功後自動接續完成該次 join、**恰一次**。續作 bypass gate
                    // （設名後 displayName 由 template onChange 非同步刷新，此刻可能尚未落地，
                    // 若再跑 gate 會誤判暱稱未設而重開 modal——比照留言 pill 設名後直接開
                    // composer 的「直接接續」語意）。
                    let pendingJoin = nicknameController.pendingJoinEvent
                    nicknameController.dismiss()
                    if compose { composerController?.open() }
                    completePendingEventJoin(pending: pendingJoin) { eid, keyword in
                        feedModel?.forwardJoinEventBypassingGate(eid: eid, keyword: keyword)
                    }
                },
                onFailure: { [weak nicknameController] message in
                    nicknameController?.failSubmit(message: message)
                }),
            onProductTap: productTap,
            // Footer / channel 分享 (dropin-player-default-share-sheet, B 案): host override wins;
            // else re-emit `VIDEO_SHARE_REQUEST` and, ONLY if the host did NOT intercept it
            // (`performShare()` returns false), present the default system share sheet for the
            // channel. Hosts that intercept the event keep their own UI (zero change); unwired
            // hosts now get a working share instead of a no-op.
            onShare: { [weak player, weak shellModel] in
                guard let player = player else { return }
                if let custom = config.onShare {
                    custom(player)
                } else if !player.performShare() {
                    Self.presentChannelShare(from: player, shareUrl: shellModel?.shareUrl ?? "")
                }
            },
            // 「現正直播」右緣半藥丸鈕 (rb-ios-live-now-pill)：唯一擁有目前偵測到的直播的一方
            // 是 `coordinator.liveNowController`，故 controller 原樣轉發；tap → 讀出當下
            // `liveNow`（可能在 tap 這一刻已被下一輪輪詢換掉／清空，屬預期行為，非 race）→
            // host override 或預設 in-place 換片（`applyGoLiveSwitch`，比照 `onPickHot`；
            // fix-ios-live-now-pill-tap-and-size 問題 1 — see that function's doc comment for the
            // regression its `onVideoSwitchedItem` fire closes）。防禦性 fallback（正常不會走到——
            // `buildModels(template:coordinator:)` 早於本函式被呼叫，已無條件建構
            // `coordinator.liveNowController`）改用同一個純函式 `resolvedLiveNowShopId`
            // （ios-live-now-pill-auto-shopid-turnkey；`buildModels` 與本函式是兩個不同的
            // `private func`，無法共用區域變數，改為兩處各自呼叫同一份純函式以保證公式一致），
            // 避免這裡與真正啟動輪詢的建構點對 `showsLiveNowPill` 的遵守程度不一致。
            liveNowController: coordinator.liveNowController ?? LiveNowPollController(shopId: resolvedLiveNowShopId(
                showsLiveNowPill: config.showsLiveNowPill,
                explicitShopId: config.shopId,
                configuredShopId: Livebuy.currentShopId())),
            onGoLive: { [weak player, weak coordinator] in
                guard let player = player,
                      let live = coordinator?.liveNowController?.liveNow else { return }
                if let custom = config.onGoLive {
                    custom(player, live)
                } else {
                    applyGoLiveSwitch(live, coordinator: coordinator,
                                     load: { player.load(videoId: $0) },
                                     onVideoSwitched: config.onVideoSwitched,
                                     onVideoSwitchedItem: config.onVideoSwitchedItem)
                }
            },
            // 商品列表列縮圖點擊 → 影片跳轉到商品介紹時間（issue 5）。預設 seek 到 `beginTime`
            // （VOD / replay；live 由 core `seek` gate 略過；`beginTime == nil` 不 seek）。
            onSeekToProductIntro: { [weak player] product in
                guard let player = player else { return }
                if let custom = config.onSeekToProductIntro {
                    custom(player, product)
                } else if let begin = product.beginTime {
                    player.seek(seconds: Double(begin))
                }
            },
            // 商品列表列分享鈕 → 系統分享，連結帶商品介紹時間 `?t=beginTime`（issue 6）。
            // 預設以 `shellModel.shareUrl` + `?t=` present 系統分享；shareUrl 空 → 退回 performShare()。
            onShareProduct: { [weak player, weak shellModel] product in
                guard let player = player else { return }
                if let custom = config.onShareProduct {
                    custom(player, product)
                } else {
                    Self.presentProductShare(from: player, shareUrl: shellModel?.shareUrl ?? "", product: product)
                }
            },
            onSend: { [weak template] text in template?.sendChat(text) },
            onSkip: { [weak player] in
                guard let player = player else { return }
                if let custom = config.onSkip { custom(player) } else { player.skipStart() }
            },
            // 立即觀看 → advance in place to next.first; guard nil so a missing next no-ops.
            onWatchNext: { [weak player, weak momentsModel, weak coordinator] in
                guard let player = player, let momentsModel = momentsModel else { return }
                if let custom = config.onWatchNext {
                    custom(player, momentsModel)
                } else {
                    guard let next = momentsModel.next.first else { return }
                    coordinator?.currentVideoId = next.id
                    coordinator?.coverVideoId = next.id
                    player.load(videoId: next.id)
                    config.onVideoSwitched?(next.id)
                    // Carry the next item's REAL cover / title (+ preview once backend sends it).
                    config.onVideoSwitchedItem?(switchedVideoItem(
                        id: next.id, cover: next.cover, title: next.title ?? "",
                        duration: next.duration, liveStatus: player.channel?.liveStatus ?? 1,
                        preview: next.preview))
                }
            },
            // 熱門卡 tap → switch in place (`LBHotItem.id` is the target video id).
            onPickHot: { [weak player, weak coordinator] hot in
                guard let player = player else { return }
                if let custom = config.onPickHot {
                    custom(player, hot)
                } else {
                    coordinator?.currentVideoId = hot.id
                    coordinator?.coverVideoId = hot.id
                    player.load(videoId: hot.id)
                    config.onVideoSwitched?(hot.id)
                    // Carry the hot item's REAL cover / title (+ preview once backend sends it)
                    // (`LBHotItem.duration` is a formatted String, not seconds → pass 0).
                    config.onVideoSwitchedItem?(switchedVideoItem(
                        id: hot.id, cover: hot.cover, title: hot.title,
                        duration: 0, liveStatus: player.channel?.liveStatus ?? 1,
                        preview: hot.preview))
                }
            },
            // 取消 → stop the auto-next countdown AND close the whole session
            // (rb-ios-endscreen-live-empty-state): the 熱門變體 fallback「取消」used to
            // reveal is retired, so there is nothing left to fall back to — reuses
            // `resolvedDismiss` (the SAME `config.onDismiss`-aware resolution `onDismiss`
            // below uses), so this closes correctly for BOTH the bare `LivebuyPlayer`
            // (raw `player.dismiss(animated:)`) AND `LivebuyPlayerPresenter` (whose
            // `composedConfig.onDismiss` override routes to `closeSession()`).
            onCancel: { [weak player] in
                guard let player = player else { return }
                if let custom = config.onCancel {
                    custom(player)
                } else {
                    player.cancelAutoNext()
                    resolvedDismiss(player)
                }
            },
            // 重試 reloads what the player is actually SHOWING.
            onRetry: { [weak player, weak coordinator] in
                guard let player = player else { return }
                if let custom = config.onRetry { custom(player) } else { player.load(videoId: coordinator?.currentVideoId ?? videoId) }
            },
            onDismiss: { [weak player] in
                guard let player = player else { return }
                resolvedDismiss(player)
            },
            // 「更多商品」推薦格 — productId → 真實 LBProduct（core `channel.goods` ∪
            // `channel.otherGoods`；`other_goods[]` 本來就是完整 LBProduct 陣列，不需多打一次 API，
            // rb-ios-product-detail-recommendations §5）。
            onResolveProduct: { [weak player] productId in
                guard let channel = player?.channel else { return nil }
                return channel.goods.first(where: { $0.id == productId })
                    ?? channel.otherGoods.first(where: { $0.id == productId })
            },
            // 推薦卡播放圖示 → 換片（design.md D3），比照上面 `onPickHot` 的核心動作
            // （`player.load(videoId:)` + `config.onVideoSwitched`）——sheet stack 不連動關閉，
            // 呼叫端（`ProductSheetsOverlayView`）保證這條路徑 MUST NOT 呼叫 dismissDetail()。
            // `LBProductRecommendation` 沒有 cover/title/duration，故不比照 `onPickHot` 呼叫
            // `config.onVideoSwitchedItem`（資料不足，非疏漏）。
            onSwitchVideo: { [weak player, weak coordinator] videoId in
                guard let player = player, !videoId.isEmpty else { return }
                coordinator?.currentVideoId = videoId
                coordinator?.coverVideoId = videoId
                player.load(videoId: videoId)
                config.onVideoSwitched?(videoId)
            },
            // 留言檢舉與封鎖（rb-ios-comment-moderation）：綁同一個 template 的 live bridge。
            moderationModel: coordinator.moderationModel ?? ModerationModel())
    }

    /// Retains the reference-ui models + the single overlay hosting controller for the
    /// player's lifetime, tracks cover-vs-shown video identity (in-place switches), and owns
    /// the app-lifecycle observers (background→auto-PiP AND foreground→resume).
    public final class Coordinator {
        var model: PlayerShellModel?
        var momentsModel: MomentsModel?
        var productModel: ProductSheetsModel?
        var feedModel: FeedWinModel?
        /// 留言檢舉與封鎖 bridge（rb-ios-comment-moderation）。綁同一個 template；shopId 與條款同意持久化由
        /// view-model 自行處理（`player.channel.shop.id`、UserDefaults `lb_moderation_terms_accepted`），
        /// host 不需注入任何東西。
        var moderationModel: ModerationModel?
        var composerController: ChatComposerController?
        var nicknameController: NicknamePromptController?
        var loginController: LoginPromptController?
        /// 「現正直播」右緣半藥丸鈕 (rb-ios-live-now-pill) 的輪詢生命週期擁有者. Created once in
        /// `buildModels` (config.shopId — `nil` → the poller inside never actually starts) and
        /// `stop()`-ped in `teardownLifecycleObservers()`, symmetric with `start()`.
        var liveNowController: LiveNowPollController?
        var overlayHost: UIViewController?   // type-erased (PlayerOverlayRootView host)

        weak var player: LivebuyPlayerViewController?
        /// The last `videoId` prop the representable consumed (cover identity).
        var coverVideoId: String?
        /// What the player actually shows — cover loads AND default in-place switches.
        var currentVideoId: String?

        // MARK: VTT subtitle pipeline (rb-ios-subtitle-vtt-caption-display)

        /// Removal token for the SECOND independent `DefaultPlayerTemplate.addObserver` this
        /// change registers (deliberately NOT `LivebuyPlayerViewController.onChannelRefresh` /
        /// `.onMomentStateChange` — both are single-owner closures already claimed by
        /// `TemplateAttachment.swift`; see `refreshSubtitleCuesIfChannelChanged`'s doc comment).
        var subtitleObserverToken: LBTemplateObserverToken?
        /// The template the token above was registered on — held weakly ONLY to remove the
        /// observer in `teardownLifecycleObservers()` (mirrors the `pipListenerToken` pattern).
        weak var subtitleObserverTemplate: DefaultPlayerTemplate?
        /// The channel id the subtitle pipeline last fetched (or started fetching) for. `nil`
        /// until the first fetch attempt. Used to de-dupe: the observer above fires on EVERY
        /// moment/chrome state change, not just a genuine channel switch.
        var lastFetchedSubtitleChannelId: String?

        // MARK: App-lifecycle wiring (background auto-PiP + foreground resume)

        /// `didEnterBackground` observer — forwards to core `requestAutoPiP()`.
        private var bgObserver: NSObjectProtocol?
        /// PAIRED `willEnterForeground` observer (ios-refui-player-foreground-resume) — drives the
        /// resume state machine so a background fallback-pause is un-frozen on return.
        private var fgObserver: NSObjectProtocol?
        /// Pure background→foreground resume state machine (owns the `armed` latch). See
        /// `ForegroundResumeController`. Strongly held here; its closures capture weakly (no cycle).
        private var resumeController: ForegroundResumeController?
        /// ACTUAL OS-PiP state, maintained by the aux `PIP_STATE_CHANGE` listener below. Read by the
        /// resume gate so a genuine PiP return is left to AVKit's PiP restore (no double-resume).
        private var isInPiP: Bool = false
        /// Aux (non-primary) `PIP_STATE_CHANGE` listener. Retained here because core holds aux
        /// listeners weakly (`addEventListener`); it NEVER intercepts, so the host's primary
        /// listener is untouched.
        private let pipStateListener = PiPStateAuxListener()
        /// Removal token for `pipStateListener` (`player.removeEventListener`).
        private var pipListenerToken: LBListenerToken?

        // MARK: VOD-ended auto-close (rb-ios-vod-ended-no-next-close)

        /// Debounced「`.advance` + VOD／回放播完 + 無 next → 關閉」decision. Armed in
        /// `armVodEndedClose`, cancelled in `teardownLifecycleObservers()`.
        var vodEndedCloseGate: VodEndedCloseGate?
        /// Aux (non-primary) `VIDEO_STATE_CHANGE` listener feeding the gate. Player state is
        /// observed through THIS aux listener — NOT `player.onStateChange` (a single-owner closure;
        /// taking it over would clobber whoever owns it). Retained here (core holds aux weakly).
        private let videoStateListener = VideoStateAuxListener()
        /// Removal token for `videoStateListener`.
        private var videoStateListenerToken: LBListenerToken?
        /// Test-only hook (`*ForTesting`): fired on main right after the aux-listener path fed the
        /// gate, so a test can wait for the background→main hop deterministically. `nil` in
        /// production (no behavior change).
        var onVodEndedGateFedForTesting: (() -> Void)?

        /// Build the gate and subscribe the aux listener. On every `VIDEO_STATE_CHANGE` (delivered
        /// on the dispatcher's background queue) hop to main and re-read THIS player's own
        /// `playerState` / `channel` (the dispatcher is process-global — never trust the payload).
        func armVodEndedClose(for player: LivebuyPlayerViewController,
                              behavior: @escaping () -> LBVodEndBehavior,
                              scheduler: @escaping VodEndedCloseScheduler,
                              close: @escaping (LivebuyPlayerViewController) -> Void) {
            vodEndedCloseGate = VodEndedCloseGate(scheduler: scheduler) { [weak player] in
                guard let player = player else { return }
                close(player)
            }
            videoStateListener.onVideoStateChange = { [weak self, weak player] advanceExhausted in
                DispatchQueue.main.async {
                    guard let self = self, let player = player else { return }
                    self.feedVodEndedCloseGate(state: player.playerState,
                                               liveStatus: player.channel?.liveStatus,
                                               nextIsEmpty: player.channel?.next.isEmpty ?? true,
                                               behavior: behavior(),
                                               advanceExhausted: advanceExhausted)
                    self.onVodEndedGateFedForTesting?()
                }
            }
            videoStateListenerToken = player.addEventListener(videoStateListener)
        }

        /// Map one observed player snapshot onto the gate. `liveStatus == nil` == no channel
        /// (e.g. after `unload()`); `liveStatus == 1` is the ONLY live value — a finished-live 回放
        /// (`3`) counts as non-live and closes like any VOD.
        /// `advanceExhausted` (rb-ios-vod-advance-exhausted-close): the core tagged this `ended` with
        /// `advance_exhausted: true` — it skipped every unplayable `next` candidate — so treat it as
        /// "no next" even though `channel.next` is still non-empty.
        func feedVodEndedCloseGate(state: LBPlayerState,
                                   liveStatus: Int?,
                                   nextIsEmpty: Bool,
                                   behavior: LBVodEndBehavior,
                                   advanceExhausted: Bool = false) {
            vodEndedCloseGate?.handleStateChange(state,
                                                 hasChannel: liveStatus != nil,
                                                 isLive: liveStatus == 1,
                                                 hasNext: !nextIsEmpty && !advanceExhausted,
                                                 behavior: behavior)
        }

        public init() {}

        /// Resolve the SWITCHED-to video's display item for a SWIPE, with its REAL cover / title,
        /// from the CURRENT channel's adjacency nav items (at switch time that channel is still the
        /// pre-switch one, so its `next.first` / `prev.first` ARE the swipe targets). Delegates the
        /// pure lookup to `resolveSwipeSwitchItem`; returns nil with no channel (caller falls back).
        func switchedItemForSwipe(id: String) -> LBVideoItem? {
            guard let ch = player?.channel else { return nil }
            return resolveSwipeSwitchItem(id: id, next: ch.next, prev: ch.prev,
                                          liveStatus: ch.liveStatus)
        }

        /// Wire the app-lifecycle transitions that keep drop-in playback correct across a
        /// background round trip. TWO paired observers:
        ///
        /// 1. `didEnterBackground` → core's existing `requestAutoPiP()`: enters OS PiP when the
        ///    host app target has the Background Modes capability + a ready PiP controller,
        ///    else FALLS BACK to `activeEngine.pause()` (`LivebuyPlayerViewController.swift:1309`)
        ///    — the drop-in's ONLY source of background pausing. `didEnterBackground` fires only on
        ///    a real background (not transient interruptions), so it never over-triggers; core
        ///    guards `enablePiP` + capability and falls back safely if PiP is impossible.
        /// 2. `willEnterForeground` → `ForegroundResumeController.appWillEnterForeground()`: un-freezes
        ///    that fallback pause on return (ios-refui-player-foreground-resume). BEFORE this change
        ///    iOS had only the pause half — the video stayed frozen on the paused frame. This is the
        ///    iOS parity of Android `PauseOnBackground`'s `ON_START → play()` (the container
        ///    `BackgroundPauseController`).
        ///
        /// Design points (see `ForegroundResumeController`):
        /// - The resume GATE is a「was playing when we backgrounded」latch captured in
        ///   `appDidEnterBackground()` (called BEFORE `requestAutoPiP()` so it reads the pre-pause
        ///   state) — NOT the live `playerState == .paused`. The IVS live backend never maps to
        ///   `.paused` (`IVSLivePlaybackEngine.player(_:didChangeState:)` has no `.paused` case), so
        ///   a backgrounded live stays stale-`.playing`; a `.paused` gate would never fire for live.
        /// - The resume ACTION is `player.play()` (idempotent un-freeze, works for AVPlayer VOD AND
        ///   IVS live), NOT `performBackToLive()` — the latter is gated by `inReplayMode`
        ///   (`OperationPanelView.simulateBackToLiveTap`, `:229`) and is a no-op for a
        ///   merely-paused (not scrubbed) live.
        /// - Resume TIMING is gated on the ACTUAL PiP state (`isInPiP`, tracked via the aux
        ///   `PIP_STATE_CHANGE` listener): a genuine PiP return is still `active` at
        ///   `willEnterForeground` (the system posts `didStopPictureInPicture` only after the
        ///   return), so instead of resuming THERE (mid-restore contention) we DEFER — record the
        ///   intent and resume from the aux listener when PiP flips `active → false` (restore done).
        ///   This fixes「user paused IN the PiP window, returned to App, stayed frozen」: AVKit's PiP
        ///   restore only re-parents the video, it does NOT un-pause a manually-paused stream, so the
        ///   container owns that resume (`ForegroundResumeController.pipDidExit()`). fallback-pause
        ///   (PiP never entered) still resumes immediately on `willEnterForeground`.
        /// - `willEnterForeground` (not `didBecomeActive`): it is PAIRED with `didEnterBackground`,
        ///   so it fires only on a real foreground; `didBecomeActive` also fires after a transient
        ///   interruption (Control Center / notification pull) that never backgrounded, which would
        ///   be a spurious resume (the latch also guards this, but the pairing is cleaner + earlier).
        func armAutoPiP(for player: LivebuyPlayerViewController) {
            self.player = player

            // Pure resume state machine — closures capture WEAKLY (Coordinator strongly holds it).
            resumeController = ForegroundResumeController(
                isPlaying: { [weak player] in player?.playerState == .playing },
                isInPiP:   { [weak self] in self?.isInPiP == true },
                resume:    { [weak player] in player?.play() })

            // Track ACTUAL OS-PiP state via an aux (non-primary) listener — coexists with the host's
            // primary listener; core holds it weakly so `pipStateListener` is retained by `self`.
            // On PiP EXIT (`active == false`, restore done) also drive the resume state machine's
            // deferred `pipDidExit()`: the「real PiP → user paused in PiP → returned to App」case
            // records `resumeOnPiPExit` on `willEnterForeground` (PiP still active then) and resumes
            // HERE, because AVKit's PiP restore does NOT un-pause a manually-paused stream.
            pipStateListener.onActiveChange = { [weak self] active in
                self?.isInPiP = active
                if !active { self?.resumeController?.pipDidExit() }
            }
            pipListenerToken = player.addEventListener(pipStateListener)

            bgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil, queue: .main) { [weak self, weak player] _ in
                    // Capture wasPlaying BEFORE requestAutoPiP() — its fallback may pause.
                    self?.resumeController?.appDidEnterBackground()
                    player?.requestAutoPiP()
                }
            fgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil, queue: .main) { [weak self] _ in
                    self?.resumeController?.appWillEnterForeground()
                }
        }

        /// Remove both lifecycle observers + the aux PiP listener. Idempotent (safe to call from
        /// BOTH `dismantleUIViewController` and `deinit`): each token is niled after removal so a
        /// second call is a no-op and never crashes.
        func teardownLifecycleObservers() {
            if let bgObserver = bgObserver {
                NotificationCenter.default.removeObserver(bgObserver)
                self.bgObserver = nil
            }
            if let fgObserver = fgObserver {
                NotificationCenter.default.removeObserver(fgObserver)
                self.fgObserver = nil
            }
            if let token = pipListenerToken {
                player?.removeEventListener(token)
                self.pipListenerToken = nil
            }
            // rb-ios-vod-ended-no-next-close: detach BEFORE dismantle's `unload()` (which sets
            // `.ended`) and drop any pending close. Both idempotent.
            if let token = videoStateListenerToken {
                player?.removeEventListener(token)
                self.videoStateListenerToken = nil
            }
            vodEndedCloseGate?.cancel()
            if let token = subtitleObserverToken {
                subtitleObserverTemplate?.removeObserver(token)
                self.subtitleObserverToken = nil
            }
            // 「現正直播」鈕輪詢 (rb-ios-live-now-pill)：對稱 `buildModels` 的 `start()`。
            // `LiveNowPollController.stop()` 本身冪等（`pollTask?.cancel(); pollTask = nil`），
            // 故本函式既有的「安全重複呼叫」不變式對這行也成立。
            liveNowController?.stop()
        }

        deinit {
            teardownLifecycleObservers()
        }
    }
}

// (ProductListSheet was removed — the product list now opens via the in-shell SheetKit
//  `.lbBottomSheet` slide-up presenter driven by `ProductSheetsModel.listPresented`, not a
//  separately-presented `UIHostingController(.pageSheet)`. rb-ios-product-list-slide-sheet.)

/// Resolve a SWIPE switch target's display item from the channel's adjacency nav arrays. The
/// swipe target is the channel's `next.first` (swipe-up) / `prev.first` (swipe-down); match by id
/// and carry that nav item's REAL `cover` / `title` / `duration`. Returns nil when `id` is not an
/// adjacency target (caller falls back to an empty-cover placeholder item). `prev[]` items carry
/// no `title` (backend omits it) → "". Pure (no UIKit / VC) so the lookup is unit-testable.
func resolveSwipeSwitchItem(id: String, next: [LBNavItem], prev: [LBNavItem],
                            liveStatus: Int) -> LBVideoItem? {
    guard let nav = next.first(where: { $0.id == id })
            ?? prev.first(where: { $0.id == id }) else { return nil }
    return switchedVideoItem(id: id, cover: nav.cover, title: nav.title ?? "",
                             duration: nav.duration, liveStatus: liveStatus,
                             preview: nav.preview)
}

/// Drop-in product-tap resolution (rb-ios-pinned-intro-card-product-tap-config): the host's
/// `config.onProductTap` when set (the default is then NOT called), else `fallback` (default
/// `player.performProductTap` → core `simulateProductTap` → SDK product-detail sheet). Shared by
/// the product-list rows and the shell's pinned / now-introducing cards. `fallback` is injectable
/// so a test can assert the branch without a real core round-trip.
func routeDropInProductTap(
    _ product: LBProduct,
    player: LivebuyPlayerViewController,
    onProductTap: ((LivebuyPlayerViewController, LBProduct) -> Void)?,
    fallback: (LivebuyPlayerViewController, LBProduct) -> Void = { $0.performProductTap($1) }
) {
    if let custom = onProductTap { custom(player, product) } else { fallback(player, product) }
}

/// Build the `LBVideoItem` reported via `onVideoSwitchedItem` after an in-place switch, from the
/// switch target's display fields — the REAL `cover` / `title` (+ `preview` once the backend
/// returns it) taken from the adjacency nav item (swipe) / hot item (hot-pick) / next item
/// (watch-next) that drove the switch. So the bound floating preview card shows the switched
/// video's REAL thumbnail — and, when `preview` is non-empty, its animated preview loop
/// (`rb-ios-collapsible-player-track-switch` + core `nav-hot-item-preview-decode-core`). KIND is
/// derived from `liveStatus` (`type == 2` when live, else `1`); `goods` left empty. `preview`
/// stays "" until the backend adds it to `/sdk/video` nav / hot items, then the card animates with
/// no further SDK change. Pure (no UIKit / I/O) so it is unit-testable.
func switchedVideoItem(id: String, cover: String, title: String,
                       duration: Int, liveStatus: Int, preview: String = "") -> LBVideoItem {
    LBVideoItem(
        id: id,
        type: liveStatus == 1 ? 2 : 1,
        title: title,
        sessionName: nil,
        cover: cover,
        preview: preview,
        duration: duration,
        publishAt: "",
        watchNum: 0,
        pvNum: 0,
        liveStatus: liveStatus,
        pin: 0,
        showPvNum: 0,
        liveurl: "",
        playbackurl: "",
        previewTime: "",
        showStock: false,
        goods: nil)
}

/// Build the `LBVideoItem` reported via `onVideoSwitchedItem` for the FOURTH in-place switch path —
/// core's SELF-DRIVEN VOD auto-advance (`.ended` → `load(next)`, surfaced as
/// `LivebuyPlayerViewController.onDidAutoAdvance(LBNavItem)` by `ios-vod-autoadvance-switched-item-core`).
/// The other three paths (swipe / hot-pick / watch-next) fire `onVideoSwitchedItem` themselves; this
/// fourth one is core-internal and bypasses them, so the container relays it here so the collapsible
/// presenter's floating card tracks the auto-advanced-to video's REAL cover / title / preview.
///
/// Reuses `switchedVideoItem` (same convention as the other three: `goods` / playback urls empty,
/// KIND derived from `liveStatus`). `liveStatus = 0` is a switch-time GUESS: auto-advance only happens
/// in a VOD / replay context (LIVE goes poll `live_end` → endScreen, never auto-advances), so the
/// next video is VOD → `type = 1`. The floating card's LIVE/VOD badge self-corrects afterward via the
/// authoritative `config.onLiveStatusChange` (rb-ios-floating-card-live-status-sync), exactly like the
/// swipe / hot-pick / watch-next paths' switch-time guesses. `nav.title` is nil for `prev[]` items but
/// auto-advance always targets `next.first` (title present) → "" only as a defensive fallback. Pure
/// (no UIKit / I/O) so it is unit-testable (rb-ios-collapsible-autoadvance-switch-sync).
func autoAdvanceSwitchedItem(_ nav: LBNavItem) -> LBVideoItem {
    switchedVideoItem(id: nav.id, cover: nav.cover, title: nav.title ?? "",
                      duration: nav.duration, liveStatus: 0, preview: nav.preview)
}

/// The auto-advance switch-sync step (rb-ios-collapsible-autoadvance-switch-sync): the body of the
/// `player.onDidAutoAdvance` closure wired in `makePlayer`, extracted as a pure function (with the
/// side effects injected via `coordinator` + `onVideoSwitchedItem`) so the iOS-specific PRE-SYNC +
/// GATE logic is unit-testable without a real `LivebuyPlayerViewController` / SwiftUI context.
///
/// GATE (iOS-specific, differs from Android): fire ONLY when the host set `onVideoSwitchedItem` — for
/// the collapsible presenter it always is (its `composedConfig` sets a latch+rebind closure), and only
/// then does the switch reach the bound `video`. A DIRECT `LivebuyPlayer` host that did NOT set
/// `onVideoSwitchedItem` gets no id-only signal on auto-advance either, so PRE-SYNCing the cover id
/// would make the next re-render's cover-guard reload BACK to the (stale) bound entry id — a
/// regression. Gating preserves that host's current no-reload behavior.
///
/// PRE-SYNC (mirrors the swipe `onDidSwitchVideo` seam): the presenter's `onVideoSwitchedItem` rebinds
/// `video = item` (next) → SwiftUI drives `updateUIViewController(videoId: next)`, whose cover-guard
/// (`coverVideoId != videoId`) would REDUNDANTLY reload (core already loaded next internally). Setting
/// the coordinator's cover / current id to next BEFORE firing makes that guard a no-op → NO extra reload.
/// The presenter's `onVideoSwitchedItem` also latches `isInternalSwitch`, so the minimized floating card
/// does NOT reopen full-screen. This function never writes the host binding, never calls `player.load`,
/// and never trips `shouldReopenOnVideoChange` directly.
func applyAutoAdvanceSwitch(_ nav: LBNavItem,
                           coordinator: LivebuyPlayer.Coordinator?,
                           onVideoSwitchedItem: ((LBVideoItem) -> Void)?) {
    guard let onSwitchedItem = onVideoSwitchedItem else { return }
    coordinator?.currentVideoId = nav.id
    coordinator?.coverVideoId = nav.id
    onSwitchedItem(autoAdvanceSwitchedItem(nav))
}

/// The 「現正直播」pill's default in-place-switch side effects (fix-ios-live-now-pill-tap-and-size,
/// 問題 1): pre-sync the coordinator's cover/current id to the target LIVE, `load` it (`player.load`
/// is INJECTED — not called directly — so this stays unit-testable without a real player / network
/// I/O), then fire `onVideoSwitched` / `onVideoSwitchedItem`. `live` is passed to
/// `onVideoSwitchedItem` AS-IS (already a real `LBVideoItem` from `LiveNowPollController.liveNow` —
/// no `switchedVideoItem(...)` reconstruction needed, unlike `onPickHot` / `onWatchNext` converting
/// an `LBHotItem` / moments "next" item).
///
/// UNCONDITIONAL (unlike `applyAutoAdvanceSwitch`'s `onVideoSwitchedItem`-gated pre-sync): this is a
/// discrete, deliberate USER TAP — the same shape as `onPickHot` / `onWatchNext` / the swipe seam's
/// `onDidSwitchVideo` (all three ALREADY pre-sync + notify unconditionally) — not a core-driven event
/// that fires for every host regardless of whether anyone is listening (auto-advance's reason for
/// gating on `onVideoSwitchedItem` being set).
///
/// Regression this closes: without the `onVideoSwitchedItem` fire, `LivebuyPlayerPresenter
/// .composedConfig` (which overrides `onVideoSwitchedItem` to keep ITS OWN `video` binding in sync)
/// never re-binds `video` to the new id. The presenter's `playerLayer` reconstructs
/// `LivebuyPlayer(videoId: v.id, ...)` on THE VERY NEXT unrelated SwiftUI re-render (position ticks
/// every second) with the STALE OLD id; `updateUIViewController`'s cover-guard
/// (`coordinator.coverVideoId != videoId`) then sees `live.id != <stale old id>` → reloads BACK to
/// the old video — silently reverting the switch this function just made ("點這顆鈕沒有實際換片").
func applyGoLiveSwitch(_ live: LBVideoItem, coordinator: LivebuyPlayer.Coordinator?,
                       load: (String) -> Void,
                       onVideoSwitched: ((String) -> Void)?,
                       onVideoSwitchedItem: ((LBVideoItem) -> Void)?) {
    coordinator?.currentVideoId = live.id
    coordinator?.coverVideoId = live.id
    load(live.id)
    onVideoSwitched?(live.id)
    onVideoSwitchedItem?(live)
}

// MARK: - VTT subtitle pipeline (rb-ios-subtitle-vtt-caption-display)
//
// `CaptionOverlayView` is pure presentation and core exposes no active-caption TEXT (only
// `SubtitleTrack.{available,enabled}` booleans) — the turnkey `LivebuyPlayer` container is
// responsible for fetching + parsing `channel.subtitle_url` (a WebVTT file) and feeding the
// result into `PlayerShellModel.subtitleCues`, which `PlayerShellView` reads via
// `VTTSubtitleParser.activeCue(_:at:)`. See design.md Decision 2 for the full history of why
// this is wired via `DefaultPlayerTemplate.addObserver` (registered in `buildModels`) rather
// than `LivebuyPlayerViewController.onChannelRefresh` / `.onMomentStateChange` — both are
// single-owner closures already claimed by `TemplateAttachment.swift` for the template's own
// channel/moment-state ingestion (including `SubtitleTrack` itself); reassigning either here
// would silently break that pipeline instead of adding to it.

/// Pure: does `channel` carry a fetchable subtitle track? `isSubtitle == 1` gates whether
/// captions are configured for this video at all (mirrors core's own `SubtitleTrack.configure`
/// derivation, `LivebuyPlayerViewController.configureFromChannel`); a non-empty (post-trim)
/// `subtitleUrl` is needed to actually fetch anything.
func channelHasFetchableSubtitle(isSubtitle: Int, subtitleUrl: String) -> Bool {
    isSubtitle == 1 && !subtitleUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

/// Pure: should a just-completed subtitle fetch for `fetchedForChannelId` be applied to the
/// model, given the channel CURRENTLY bound to the player is `currentChannelId`? Guards against
/// a slow, now-stale fetch (the viewer switched video before the earlier VTT download finished)
/// clobbering the model with cues for the WRONG video.
func shouldApplySubtitleCues(fetchedForChannelId: String, currentChannelId: String?) -> Bool {
    fetchedForChannelId == currentChannelId
}

/// Injected VTT-fetch side effect — the seam a test substitutes a fake for (no real network).
/// `completion` receives the decoded UTF-8 body, or `nil` on any failure (no data / bad
/// encoding / transport error) — this pipeline is silently best-effort (see
/// `fetchAndApplySubtitleCues`'s doc comment).
typealias SubtitleVTTFetcher = (URL, @escaping (String?) -> Void) -> Void

/// Default `SubtitleVTTFetcher`: a plain `URLSession.shared.dataTask`, mirroring
/// `RemoteStillImageView`'s existing URLSession usage in `CarouselCardView.swift`. No caching, no
/// retry — a VTT file is small and fetched at most once per channel (de-duped by
/// `refreshSubtitleCuesIfChannelChanged`).
let defaultSubtitleVTTFetcher: SubtitleVTTFetcher = { url, completion in
    URLSession.shared.dataTask(with: url) { data, _, _ in
        completion(data.flatMap { String(data: $0, encoding: .utf8) })
    }.resume()
}

/// Fetch + parse + apply `channel`'s VTT subtitles into `coordinator.model.subtitleCues`.
/// - `channel` carries no fetchable subtitle (`channelHasFetchableSubtitle` false) or the URL
///   fails to resolve (`ReferenceUIImageURL.make`, reused as-is — despite its name it already
///   does the right thing for a VTT URL: trim, empty->nil, http->https upgrade) -> clears
///   `subtitleCues` to `[]` (drops any stale previous video's cues) and returns synchronously.
/// - Otherwise fetches via `fetcher`, parses on completion, and — back on the main queue —
///   re-checks `shouldApplySubtitleCues` against the player's CURRENT channel id before writing.
///   A fetch/decode/parse failure (or a stale re-check) leaves `subtitleCues` at whatever it
///   already is; no crash, no retry, no event (core itself has no opinion on VTT fetch failures
///   either — this pipeline is reference-ui-only, best-effort).
func fetchAndApplySubtitleCues(
    channel: LBChannel,
    coordinator: LivebuyPlayer.Coordinator?,
    fetcher: @escaping SubtitleVTTFetcher = defaultSubtitleVTTFetcher
) {
    guard channelHasFetchableSubtitle(isSubtitle: channel.isSubtitle, subtitleUrl: channel.subtitleUrl),
          let url = ReferenceUIImageURL.make(channel.subtitleUrl) else {
        coordinator?.model?.subtitleCues = []
        return
    }
    fetcher(url) { [weak coordinator] raw in
        let cues = raw.map(VTTSubtitleParser.parse) ?? []
        DispatchQueue.main.async {
            guard let coordinator = coordinator,
                  shouldApplySubtitleCues(
                      fetchedForChannelId: channel.id,
                      currentChannelId: coordinator.player?.channel?.id) else { return }
            coordinator.model?.subtitleCues = cues
        }
    }
}

/// Observer callback registered on the template's multi-observer registry (`buildModels`):
/// de-dupes on `channel.id` (the observer fires on EVERY moment/chrome state change, not just a
/// genuine channel switch) before delegating to `fetchAndApplySubtitleCues`. Marks
/// `lastFetchedSubtitleChannelId` BEFORE the async fetch starts so repeated observer firings for
/// the SAME still-in-flight channel don't spawn duplicate concurrent fetches. No bound player /
/// channel yet (still loading) -> no-op (the observer fires again once the channel lands).
/// `fetcher` forwards to `fetchAndApplySubtitleCues` (default `defaultSubtitleVTTFetcher`) — the
/// injection seam a test substitutes a fake for, so the de-dupe guard is verifiable by fetch
/// CALL COUNT, not just by reading back `lastFetchedSubtitleChannelId`.
func refreshSubtitleCuesIfChannelChanged(
    coordinator: LivebuyPlayer.Coordinator?,
    fetcher: @escaping SubtitleVTTFetcher = defaultSubtitleVTTFetcher
) {
    guard let coordinator = coordinator, let channel = coordinator.player?.channel else { return }
    guard channel.id != coordinator.lastFetchedSubtitleChannelId else { return }
    coordinator.lastFetchedSubtitleChannelId = channel.id
    fetchAndApplySubtitleCues(channel: channel, coordinator: coordinator, fetcher: fetcher)
}

// MARK: - Background→foreground resume (ios-refui-player-foreground-resume)

/// Pure background→foreground resume state machine. iOS counterpart of Android
/// `BackgroundPauseController`, but it owns ONLY the「resume half」: the background-PAUSE half is
/// done INDIRECTLY by core `requestAutoPiP()`'s fallback `activeEngine.pause()`
/// (`LivebuyPlayerViewController.swift:1309`) when the host lacks the Background Modes capability /
/// a ready PiP controller. Before this controller existed, iOS had only that pause half → the
/// video stayed frozen on the paused frame on foreground return.
///
/// TESTABILITY (internal-testability): every environment access is an injected closure — no UIKit /
/// notification / view-controller dependency — so all branches are unit-testable off-Simulator
/// (mirrors Android `PlayerLifecyclePauseTest`). The `Coordinator`'s observer add/remove + aux
/// listener wiring is verified by code-reading + build + the existing suite / snapshots staying
/// green (the SDK VC + PiP are not deterministically drivable headless).
///
/// SEAMS:
/// - `isPlaying`: was the player playing at the moment we entered background? (= `playerState ==
///   .playing`). The resume gate MUST use THIS latch, NOT the live `playerState == .paused`: the
///   IVS live backend never maps to `.paused` (`IVSLivePlaybackEngine.player(_:didChangeState:)`
///   has no `.paused` case, `.idle` is a no-op), so a backgrounded live stays stale-`.playing` and
///   a `.paused` gate would never fire for live — the exact case the user reported.
/// - `isInPiP`: is the app CURRENTLY in real OS PiP? Read FRESH on every foreground so a genuine
///   PiP return can be DEFERRED to the moment PiP actually ends (see below).
/// - `resume`: `player.play()` — an idempotent un-freeze that works for BOTH AVPlayer VOD and IVS
///   live. It MUST NOT be `performBackToLive()`, which is gated by `inReplayMode`
///   (`OperationPanelView.simulateBackToLiveTap`, `:229`) and is a no-op for a merely-paused (not
///   scrubbed) live.
///
/// TWO BACKGROUND-PAUSE SOURCES, TWO RESUME TIMINGS:
/// - (a) FALLBACK PAUSE (PiP impossible): `requestAutoPiP()` falls back to `activeEngine.pause()`.
///   PiP never enters (`isInPiP == false` throughout) → resume IMMEDIATELY on `willEnterForeground`.
/// - (b) REAL PiP + user pauses IN the PiP window: the video was playing in the PiP window; the user
///   taps pause (AVKit / `MPRemoteCommandCenter` pauses the underlying player), then taps back to the
///   App. At `willEnterForeground` the system has NOT yet posted `didStopPictureInPicture`, so
///   `isInPiP` is STILL true. We MUST NOT `play()` here — AVKit's PiP restore is mid-flight and a
///   direct `play()` would contend with it; worse, **AVKit's PiP restore only re-parents the video
///   into the App, it does NOT un-pause a stream the user manually paused in the PiP window** — so if
///   we skipped resume entirely (the earlier design) the frame stays frozen. Instead we RECORD the
///   intent (`resumeOnPiPExit = true`) and let `pipDidExit()` — called when `PIP_STATE_CHANGE` flips
///   `active → false` (restore done, PiP truly gone) — do the single `play()`.
///
/// This DELIBERATELY reverses the predecessor change's「genuine PiP return → never resume, leave it
/// to AVKit」carve-out (`2026-07-14-ios-refui-player-foreground-resume`): AVKit does not un-pause, and
/// the user reported they expect playback to continue on return. The gate stays「was playing BEFORE
/// backgrounding」(`armed`), so a pre-background manual pause is still respected.
///
/// INVARIANTS (three guards): (1) never resume without a prior `appDidEnterBackground` (the `armed`
/// latch starts false → an initial / spurious `willEnterForeground` does nothing); (2) a genuine PiP
/// return does NOT resume IMMEDIATELY — it defers to `pipDidExit()`; (3) `resumeOnPiPExit` is set ONLY
/// inside `appWillEnterForeground` (App is FOREGROUND), so a PiP closed while the App is still in the
/// BACKGROUND (no `willEnterForeground` fired) leaves it false → `pipDidExit()` does NOT resume.
/// `appDidEnterBackground()` MUST be called BEFORE the container forwards `requestAutoPiP()`, so the
/// latch captures the PRE-pause playing state.
final class ForegroundResumeController {

    private var armed = false
    /// Deferred-resume intent for the「real PiP → user paused in PiP → returned to App」case: set true
    /// in `appWillEnterForeground` when returning WHILE still in PiP; consumed once by `pipDidExit()`.
    private var resumeOnPiPExit = false
    private let isPlaying: () -> Bool
    private let isInPiP: () -> Bool
    private let resume: () -> Void

    init(isPlaying: @escaping () -> Bool,
         isInPiP: @escaping () -> Bool,
         resume: @escaping () -> Void) {
        self.isPlaying = isPlaying
        self.isInPiP = isInPiP
        self.resume = resume
    }

    /// Entering background: latch「was playing」. MUST run BEFORE `requestAutoPiP()` (whose fallback
    /// may pause), so the latch reflects the pre-pause state.
    func appDidEnterBackground() {
        armed = isPlaying()
    }

    /// Returning to foreground. Only acts when we were playing when backgrounded (`armed`):
    /// - NOT in PiP (fallback-pause case) → resume IMMEDIATELY.
    /// - Still in PiP (user paused in the PiP window, `didStopPictureInPicture` not yet posted) → do
    ///   NOT resume now; record `resumeOnPiPExit` so `pipDidExit()` resumes once PiP truly ends (AVKit
    ///   restore does not un-pause).
    /// Always clears `armed` afterward (the intent, if any, has been transferred to `resumeOnPiPExit`),
    /// so a repeat foreground without a new background does nothing and each round trip re-arms
    /// independently. When `armed` is false (pre-background manual pause) neither resume nor the intent
    /// latch fires — the user's pause is respected.
    func appWillEnterForeground() {
        if armed {
            if isInPiP() {
                resumeOnPiPExit = true
            } else {
                resume()
            }
        }
        armed = false
    }

    /// PiP truly ended (`PIP_STATE_CHANGE` `active → false`, forwarded by the container's aux listener).
    /// Resume the ONE deferred `willEnterForeground`-in-PiP case, then clear the intent. Because
    /// `resumeOnPiPExit` is set ONLY on a foreground return, a PiP dismissed while the App is still
    /// backgrounded leaves it false → no resume (we never wake playback in the background). The
    /// underlying `resume()` (`player.play()`) is idempotent, so「returned without pausing in PiP」is a
    /// harmless no-op.
    func pipDidExit() {
        if resumeOnPiPExit {
            resume()
            resumeOnPiPExit = false
        }
    }
}

/// Auxiliary (non-primary) `LivebuyEventListener` that tracks the ACTUAL OS-PiP state by observing
/// `PIP_STATE_CHANGE` (`LBEvent.pipStateChange`, params `["active": Bool]`, dispatched by core's
/// `pipManager.onPiPStart/onPiPStop`). Mirrors `PowerProfileAuxListener`: it NEVER intercepts
/// (returns `false`), so the host's primary listener still sees the event and core default
/// semantics stay intact. Held STRONGLY by `Coordinator` (core holds aux listeners weakly — the
/// caller must retain).
final class PiPStateAuxListener: NSObject, LivebuyEventListener {

    /// Invoked with the new PiP-active value on every `PIP_STATE_CHANGE`.
    var onActiveChange: ((Bool) -> Void)?

    func onEventTriggered(
        eventName: String,
        params: [String: Any],
        cartCallback: LBCartResultCallback?,
        shareContext: LBShareContext?
    ) -> Bool {
        if eventName == LBEvent.pipStateChange, let active = params["active"] as? Bool {
            onActiveChange?(active)
        }
        return false   // non-primary aux listener: never intercept
    }
}

/// Wrapper navigation controller of the drop-in player (rb-ios-player-wide-screen-hide-status-bar).
///
/// Sets the child player's side insets: equal to this controller's, or zero on a wide screen whose
/// status bar is hidden, so the controls use the whole width. UIKit does not do this by itself:
/// on iPhone Duo's inner display the child keeps the status-bar column's 84 pt after it hides.
final class LBPlayerNavigationController: UINavigationController {
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applySideInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        applySideInsets()
    }

    deinit { LBCameraColumn.shared.release(ObjectIdentifier(self)) }

    private func applySideInsets() {
        guard let child = topViewController else { return }
        let hidden = view.window?.windowScene?.statusBarManager?.isStatusBarHidden == true
        let takesColumn = hidden && lbIsWideScreen(view.bounds.size)
        let corrected = lbSideInsetCorrection(container: takesColumn ? .zero : view.safeAreaInsets,
                                              child: child.view.safeAreaInsets,
                                              applied: child.additionalSafeAreaInsets)
        if corrected != child.additionalSafeAreaInsets { child.additionalSafeAreaInsets = corrected }
        LBCameraColumn.shared.update(takesColumn ? view.safeAreaInsets.right : 0, by: self)
    }
}
