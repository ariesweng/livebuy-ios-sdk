import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - LivebuyPlayerPresenter — collapsible player presentation convenience
//
// Spec: `reference-ui-rendering/spec.md`
//   § "LivebuyReferenceUI 提供 collapsible 播放器 presenter（一行 sheet + minimize→懸浮預覽）".
//
// `LivebuyPlayer` is a `UIViewControllerRepresentable` — the host decides HOW it is
// presented, so the container cannot own the minimize→floating-preview collapse (it can
// neither dismiss its presenter nor raise a sibling overlay in the host's tree). That is
// why `LivebuyPlayer.onMinimize` defaults to the core `player.minimize()` seam and each
// host re-implements the in-app floating preview itself.
//
// This modifier PROMOTES that wiring into the package: `someHostView.livebuyPlayer(video:
// $presented)` gives a host a full-screen turnkey player that collapses to a floating
// `FloatingWidgetView` on minimize — in ONE line. The resting corner defaults to bottom-right
// and, since rb-ios-floating-widget-position, can be switched to bottom-left via the `position`
// parameter (host-injected raw `extensions.floating_setting.position`). The resting/drag-clamp
// INSET (how far the card sits from those edges) defaults to `CGSize(width: 12, height: 24)`
// and, since rb-ios-collapsible-player-floating-inset, can be overridden via the `inset`
// parameter — a pure host STYLING preference (e.g. to clear the host's own tab bar), NOT a
// backend wire value (unlike `position`, `floating_setting` has no inset sub-field). It composes
// ONLY existing pieces (`LivebuyPlayer` + the family-5 `FloatingWidgetView` + the sibling
// `LivebuyLiveEntry`'s `LBFloatingEntryPosition`); it adds NO view-model, NO pixels, and does
// NOT change `LivebuyPlayer`. Dependency direction stays one-way `reference-ui → template → core`.

/// The presentation phase of a collapsible player, derived purely from the host binding +
/// the minimized flag (extracted for unit testing — internal-testability).
public enum CollapsiblePlayerPhase: Equatable {
    /// No session (`video == nil`).
    case closed
    /// Full-screen player presented.
    case full
    /// Collapsed to the floating preview (resting corner driven by `position`, default
    /// bottom-right).
    case floating
}

/// Pure phase derivation: no video → closed; minimized → floating; else full. The SwiftUI
/// wiring is a thin shell around this so the state logic is deterministically testable.
public func collapsiblePhase(hasVideo: Bool, isMinimized: Bool) -> CollapsiblePlayerPhase {
    guard hasVideo else { return .closed }
    return isMinimized ? .floating : .full
}

/// Whether the presenter, at the given phase, SHALL declare the home `LivebuyWidget` previews
/// COVERED via the opt-in `LivebuyWidgetVisibility.setWidgetsCovered` bridge — driving the
/// preview play-gate's third axis (`ios-refui-presenter-widget-cover-by-phase`).
///
/// `covered ⟺ phase == .full` (i.e. `hasVideo && !isMinimized`). The full-screen player is a
/// KEEP-ALIVE overlay (`playerLayer`): while `.full` it is decoding a live/VOD stream and, being
/// kept alive, KEEPS decoding even after minimize — so the N home carousel previews (each its own
/// `AVQueuePlayer`) contend for the finite hardware video decoders and stall. Declaring the home
/// previews COVERED only while `.full` makes them yield those decoders; on minimize (`.floating`)
/// the previews resume (still gated by foreground / on-screen) because the small floating card
/// alone frees enough decoding headroom, and `.closed` has no session. This is what fixes
/// "shrink the full-screen live player → home previews still don't play": the residual gap left by
/// `ios-refui-widget-host-visibility-pause` (the bridge existed but NOTHING in production ever
/// called `setWidgetsCovered`, since only THIS presenter knows the full/floating/closed phase —
/// `isMinimized` is its private `@State`, invisible to the host). Pure so the phase→cover mapping
/// is unit-testable without SwiftUI (internal-testability).
func presenterWidgetCovered(hasVideo: Bool, isMinimized: Bool) -> Bool {
    collapsiblePhase(hasVideo: hasVideo, isMinimized: isMinimized) == .full
}

/// Whether a change of the bound video's id should auto-restore the full-screen player.
/// True ONLY when a new (non-nil) video arrives while the presenter is currently minimized
/// (collapsed to the floating preview) — i.e. the host swapped in another video (tapping a
/// different carousel card) and we must close the floating card and re-present full-screen.
/// Restoring from the floating card keeps the SAME id (it only flips `isMinimized`), so that
/// path returns false here. First open (nil→id while not minimized), close (id→nil), and a
/// swap while already full-screen all return false (no action needed). Pure for unit testing
/// (internal-testability).
public func shouldReopenOnVideoChange(newVideoId: String?, isMinimized: Bool) -> Bool {
    newVideoId != nil && isMinimized
}

/// Whether `onChange(of: video?.id)` SHALL auto-restore full-screen on a `video` id change.
/// True ONLY for a HOST-driven swap (`isInternalSwitch == false`) that
/// `shouldReopenOnVideoChange` accepts (a new, non-nil video while minimized). An in-player
/// in-place switch we caused (`isInternalSwitch == true`) MUST NOT auto-restore — it keeps the
/// current minimize/full phase and only re-binds the shown video (D-2). Pure so the gate is
/// unit-testable without SwiftUI (internal-testability).
func shouldAutoRestoreOnBindingChange(
    isInternalSwitch: Bool,
    newVideoId: String?,
    isMinimized: Bool
) -> Bool {
    guard !isInternalSwitch else { return false }
    return shouldReopenOnVideoChange(newVideoId: newVideoId, isMinimized: isMinimized)
}

/// Clamp the floating preview card's committed-plus-live drag offset so the card can be
/// dragged to reposition but never pushed off-screen. The card is anchored at the resting
/// corner given by `position` (bottom-right by default: `alignment: .bottomTrailing` +
/// `inset` padding; bottom-left when `position == .leftBottom`), so its resting offset is
/// `.zero`. At the bottom-right anchor it cannot move further right / down (that would go
/// off-screen → upper bound 0) and can move left / up only until the card's far edge reaches
/// the opposite inset (lower bound, negative) — `x`/`y` ∈ `[-span, 0]`. At the bottom-left
/// anchor the same geometry is mirrored horizontally — `x` ∈ `[0, span]` (it rests at the left
/// edge, so it can only move right); `y` is unchanged (both anchors rest at the bottom).
/// Extracted as a pure function (internal-testability) so the drag bounds are unit-testable
/// without UIKit gesture plumbing. Geometrically mirrors the sibling `LivebuyLiveEntry`'s
/// `lbLiveEntryClampOffset(...position:)` (rb-ios-floating-widget-position) — same `span`
/// formula, same two-anchor shape — kept as a separate function per-container rather than
/// extracted into a shared module (see design.md D3 for why).
///
/// - Parameters:
///   - committed: the already-accumulated offset (committed on the previous drag end).
///   - translation: the live drag translation being applied this gesture.
///   - cardSize: the floating card's rendered size.
///   - containerSize: the presenter overlay container's size.
///   - inset: the resting padding (matches the overlay padding) — `width` applies to whichever
///     edge `position` anchors to (trailing for `.rightBottom`, leading for `.leftBottom`).
///   - position: the resting corner. DEFAULT `.rightBottom` — existing call sites and existing
///     tests are byte-for-byte unaffected by this parameter's addition.
/// - Returns: the clamped `committed + translation` offset.
public func clampFloatingOffset(
    committed: CGSize,
    translation: CGSize,
    cardSize: CGSize,
    containerSize: CGSize,
    inset: CGSize,
    position: LBFloatingEntryPosition = .rightBottom
) -> CGSize {
    let desiredX = committed.width + translation.width
    let desiredY = committed.height + translation.height

    // Shared "how far can the card travel" magnitude for both anchors: the card occupies
    // `cardSize` plus `inset` from its resting edge, so it can travel by
    // `containerSize - cardSize - inset` before its far edge would exit the container.
    // `max(0, …)` absorbs the degenerate case (card + inset larger than the container) by
    // clamping the span to zero — both anchors then resolve to "can't move" rather than a
    // sign flip.
    let spanX = max(0, containerSize.width - cardSize.width - inset.width)
    let spanY = max(0, containerSize.height - cardSize.height - inset.height)

    let clampedX: CGFloat
    switch position {
    case .rightBottom: clampedX = max(-spanX, min(0, desiredX))
    case .leftBottom:  clampedX = min(spanX, max(0, desiredX))
    }
    let clampedY = max(-spanY, min(0, desiredY))
    return CGSize(width: clampedX, height: clampedY)
}

/// Resolves `LivebuyPlayerConfig.enableDirectCloseButton` against the app-wide default
/// (`Livebuy.shared?.enableDirectCloseButton`, `player-direct-close-button-core`,
/// `rb-ios-player-direct-close-button`): a non-nil per-instance `configValue` OVERRIDES the
/// global preference; `nil` falls back to `globalValue`. Pure (internal-testability) — SHARED by
/// `LivebuyPlayer.buildModels()` (drives `PlayerShellModel.showCloseIcon`, i.e. WHICH icon the
/// header draws) and this file's `composedConfig` below (drives WHAT `onMinimize` actually does),
/// so the two call sites can NEVER disagree about which mode is active for a given
/// `LivebuyPlayerConfig`. Deliberately takes the already-read global value as a plain `Bool`
/// parameter (rather than reading `Livebuy.shared` itself) so this stays a trivial, side-effect-free
/// function with no SDK singleton dependency to fake in a test.
func resolvedEnableDirectCloseButton(configValue: Bool?, globalValue: Bool) -> Bool {
    configValue ?? globalValue
}

/// Rebuilds a DISPLAY-ONLY copy of `video` with `liveStatus` (and the paired `type`, using the
/// SAME `type: isLive ? 2 : 1` convention `LivebuyPlayer.switchedVideoItem` already establishes)
/// overridden to match `isLive` — the CURRENT authoritative live-status signal
/// (`PlayerShellModel.onLiveStatusChange`, channel-load-driven) — instead of `video.liveStatus`'s
/// switch-time GUESS (baked in synchronously at switch-initiation from PRE-switch adjacency
/// data; see `LivebuyPlayer.switchedVideoItem`). Every OTHER field (`cover` / `title` / `preview`
/// / `goods` / …) passes through UNCHANGED — `PlayerShellModel` doesn't carry those, so `video`
/// stays their only source. Returns `video` unchanged when its `liveStatus` already matches
/// `isLive` (no unnecessary copy). This is what fixes the live→VOD-in-place-switch-then-minimize-
/// still-shows-LIVE bug (rb-ios-floating-card-live-status-sync): `video` itself keeps carrying
/// the switch-time guess (still fine for cover/title), only the FLOATING CARD's badge derivation
/// is redirected to this single, self-correcting source of truth. Pure (no I/O) — unit-testable
/// (internal-testability).
func floatingCardDisplayItem(_ video: LBVideoItem, isLive: Bool) -> LBVideoItem {
    let targetLiveStatus = isLive ? 1 : 0
    guard video.liveStatus != targetLiveStatus else { return video }
    return LBVideoItem(
        id: video.id, type: isLive ? 2 : 1, title: video.title, sessionName: video.sessionName,
        cover: video.cover, preview: video.preview, duration: video.duration,
        publishAt: video.publishAt, watchNum: video.watchNum, pvNum: video.pvNum,
        liveStatus: targetLiveStatus, pin: video.pin, showPvNum: video.showPvNum,
        liveurl: video.liveurl, playbackurl: video.playbackurl, previewTime: video.previewTime,
        showStock: video.showStock, goods: video.goods)
}

/// Presents the turnkey `LivebuyPlayer` full-screen for the bound `video`, with a built-in
/// minimize→floating preview (resting corner defaults to bottom-right, switchable to bottom-left
/// via `position`). Attach with `View.livebuyPlayer(video:…)`.
public struct LivebuyPlayerPresenter: ViewModifier {

    /// The host's session source of truth: non-nil → present; nil → fully closed. The
    /// `LBVideoItem` provides `id` (for `load`) AND `cover`/`preview` (for the floating
    /// card thumbnail). A host with only an id passes `LBVideoItem.demo(id:live:true)`.
    @Binding var video: LBVideoItem?

    /// The host's player config. The presenter OWNS `onMinimize` / `onDismiss` (the
    /// collapse / clear); every other seam (`eventListener` / `onProductTap` / `onShare` /
    /// `onOpenProductList` / `onComment` …) passes through unchanged.
    let config: LivebuyPlayerConfig

    /// Optional theme override for the floating card. nil → resolve via the same
    /// `host options > sdkConfig.theme > minimal palette` order `LivebuyPlayer` uses.
    let themeOverride: ReferenceUITheme?

    /// The floating preview card's initial resting corner — the **raw** wire value the host
    /// reads from `POST /sdk/config`'s `data.extensions.floating_setting.position` and passes
    /// straight through (iOS `extensions` values are `AnyEquatable`, need one `.value` unwrap —
    /// see the `sdk-config` capability). DEFAULT `nil` → normalizes to the bottom-right corner,
    /// i.e. this presenter's existing resting position, so **existing host call sites need zero
    /// changes and keep their existing behaviour** (including the existing snapshot baseline).
    /// The presenter MUST NOT read `sdkConfig.extensions` itself and MUST NOT interpret backend
    /// semantics — the same boundary the sibling drop-in `LivebuyLiveEntry` already enforces for
    /// its own `config.position`. Normalization reuses `LivebuyLiveEntry.swift`'s existing public
    /// `LBFloatingEntryPosition` / `normalized(_:)` (rb-ios-floating-widget-position) — this type
    /// is NOT redefined here, so the two floating surfaces share one fallback boundary.
    let position: String?

    /// The floating preview card's resting inset — how far it sits from the resting corner's
    /// edges (`width` = distance from whichever edge `position` anchors to, trailing for
    /// `.rightBottom` / leading for `.leftBottom`; `height` = distance from the bottom, same for
    /// both anchors). Unlike `position` above, this is NOT a backend wire value: `POST
    /// /sdk/config`'s `data.extensions.floating_setting` has no inset sub-field today — this is
    /// purely a host STYLING preference (e.g. to clear the host's own tab bar / a floating CTA
    /// that would otherwise sit under the card). DEFAULT `nil` → falls back to the existing
    /// hardcoded `Self.floatingInset` (`CGSize(width: 12, height: 24)`), i.e. this presenter's
    /// existing resting padding and drag-clamp bounds, so **existing host call sites need zero
    /// changes and keep their existing behaviour** (including the existing snapshot baseline).
    /// The same value drives BOTH the resting padding AND the drag-clamp lower bound (single
    /// source — see `resolvedInset`), mirroring the sibling drop-in `LivebuyLiveEntry`'s
    /// `LivebuyLiveEntryConfig.inset` (`CGSize`, same default, same single-source guarantee).
    /// rb-ios-collapsible-player-floating-inset.
    let inset: CGSize?

    /// A host-incremented counter marking an "open intent" (e.g. a carousel tap), independent of
    /// whether the target video's `id` actually differs from the one currently bound
    /// (`ios-collapsible-player-reopen-same-video-fix`). `.onChange(of: video?.id)` alone cannot
    /// catch "user re-taps the SAME video while it's floating" — SwiftUI's `onChange(of:)` only
    /// fires when the value truly CHANGES, and re-binding the same id leaves `video?.id` byte-for-
    /// byte unchanged. Bumping `openSignal` on every open attempt (even a same-id one) gives the
    /// presenter an independent, always-firing-on-intent trigger to re-evaluate
    /// `shouldReopenOnVideoChange`. DEFAULT `0` via the `livebuyPlayer(...)` convenience function —
    /// a host that never passes it keeps this byte-for-byte at `0` forever, so its behaviour is
    /// unaffected (this `onChange` never fires for it).
    let openSignal: Int

    /// Full vs floating. `video == nil` is fully closed (this flag is only meaningful while
    /// a session exists). Reset on close.
    @State private var isMinimized: Bool = false

    /// The accumulated drag offset of the floating preview, committed on each drag end.
    /// `.zero` is the resting position at the `resolvedPosition` corner (bottom-right by
    /// default). Reset on close (so the next session re-opens at the default corner).
    @State private var committedOffset: CGSize = .zero

    /// The live drag translation while a drag is in progress (added to `committedOffset`).
    /// Reset to `.zero` on drag end (after committing into `committedOffset`).
    @State private var dragTranslation: CGSize = .zero

    /// The measured floating card size (from the card's own geometry), used to clamp the
    /// drag offset so the card can't be dragged fully off-screen. nil until first measured.
    @State private var floatingCardSize: CGSize = .zero

    /// Latch distinguishing a `video` id change WE caused (an in-player in-place switch —
    /// swipe / hot-pick / watch-next, synced via the composed `onVideoSwitched`) from a
    /// HOST-driven swap (the host setting the binding to another video). Set right before we
    /// mutate `video` on an internal switch; consumed (and cleared) in `onChange(of: video?.id)`
    /// so an internal switch does NOT trip the host-swap auto-restore (D-2). False at rest.
    @State private var isInternalSwitch: Bool = false

    /// The CURRENT authoritative live-status of the shown video
    /// (`PlayerShellModel.onLiveStatusChange`, channel-load-driven), used ONLY to correct the
    /// floating card's LIVE/VOD badge (see `floatingCardDisplayItem`). Seeded from the bound
    /// `video.liveStatus` on every id change (`.onChange(of: video?.id)`) — a reasonable guess
    /// for the brief window before the authoritative signal arrives — and corrected thereafter.
    /// `video` itself keeps carrying the switch-time guess unchanged (still fine for cover /
    /// title); only this mirror redirects the badge derivation (rb-ios-floating-card-live-status-sync).
    @State private var isVideoLive: Bool = false

    /// The presenter's designated initializer. Mirrors the synthesized memberwise init this type
    /// relied on before this change (still the shape `livebuyPlayer(...)` calls with 5 arguments,
    /// all `@State` properties defaulting), PLUS a test-only trailing parameter,
    /// `isMinimizedForTesting`, that seeds `isMinimized`'s INITIAL `@State` value — the same
    /// pattern used elsewhere in this package for a state-behind-a-real-render-pass test seam (see
    /// `LivebuyLiveEntry`'s `fetchForTesting`). DEFAULT `false` keeps every existing call site
    /// (including `livebuyPlayer(...)`, which never passes it) byte-for-byte unaffected.
    ///
    /// WHY THIS EXISTS (`ios-collapsible-player-reopen-same-video-fix`): `isMinimized` is private
    /// `@State` with no read window, and SwiftUI's per-view-identity state storage means an
    /// externally-held `LivebuyPlayerPresenter` VALUE never reflects state mutated by a LIVE render
    /// pass — the only way to get a hosted presenter STARTING already-floating (without needing to
    /// drive a full minimize interaction through a rendered `LivebuyPlayer`, which this test target
    /// has no infrastructure to simulate) is to seed the INITIAL `@State` value at construction,
    /// before SwiftUI ever mounts it. This lets a test reproduce "presenter is already floating,
    /// host re-opens the SAME video" end-to-end through a REAL SwiftUI render pass, entirely via
    /// this package's public/testable surface — no filesystem or private-state inspection needed.
    init(
        video: Binding<LBVideoItem?>,
        config: LivebuyPlayerConfig,
        themeOverride: ReferenceUITheme?,
        position: String?,
        inset: CGSize? = nil,
        openSignal: Int = 0,
        isMinimizedForTesting: Bool = false
    ) {
        self._video = video
        self.config = config
        self.themeOverride = themeOverride
        self.position = position
        self.inset = inset
        self.openSignal = openSignal
        self._isMinimized = State(initialValue: isMinimizedForTesting)
    }

    public func body(content: Content) -> some View {
        content
            // KEEP-ALIVE full player overlay (issue 5): the player is composed as a PERSISTENT
            // full-bleed overlay (NOT a `fullScreenCover`). It stays MOUNTED the whole time a
            // session exists (`video != nil`); minimize only HIDES it (opacity 0 + no hit-testing)
            // behind the floating preview card. Because the mounted `LivebuyPlayer.videoId` does
            // not change across minimize/restore, SwiftUI never rebuilds the player VC — so
            // playback CONTINUES while minimized and tapping the card to restore is an instant
            // RESUME, not a fresh `load`. (The prior `fullScreenCover` dismissed on minimize,
            // releasing the VC and restarting playback on restore.)
            .overlay(playerLayer)
            // Floating preview while minimized, anchored at the `resolvedPosition` corner
            // (default bottom-right). A full-bleed `GeometryReader` layer anchors the card at
            // that corner and applies the (clamped) drag offset, so the user can drag it
            // anywhere on screen. iOS-14-safe overlay form.
            .overlay(floatingPreviewLayer)
            // A newly-bound video (different id) while minimized → close the floating preview
            // and re-present full-screen for the new video (e.g. tapping another carousel
            // card). Tapping the floating card to RESTORE keeps the same id (it only flips
            // `isMinimized` via the card's own onTap), so it never trips this. Reset the drag
            // offset so the new video re-minimizes at the default corner.
            .onChange(of: video?.id) { newId in
                // Reseed the floating card's live-status guess for the newly bound video (first
                // open / host swap / internal switch): a fresh guess from `liveStatus` until the
                // authoritative `onLiveStatusChange` corrects it once real channel data loads (or
                // immediately, if it's already loaded — e.g. a host swap to a DIFFERENT,
                // already-known video). rb-ios-floating-card-live-status-sync.
                isVideoLive = video?.liveStatus == 1
                // An IN-PLAYER in-place switch (swipe / hot-pick / watch-next) updates `video`
                // OURSELVES (composed `onVideoSwitched`) and latches `isInternalSwitch`. That is
                // NOT a host-driven swap, so it MUST NOT auto-restore full-screen — it keeps the
                // current minimize/full phase and only re-binds the shown video (D-2). Consume the
                // latch here (NOT inside `attemptReopen` — that latch is a `video?.id`-onChange-
                // local concern, see `attemptReopen`'s doc) and skip reopen when it was set. (A
                // host swap leaves the latch false → falls through to `attemptReopen`.)
                let wasInternalSwitch = isInternalSwitch
                isInternalSwitch = false   // consume the latch on every id change
                if !wasInternalSwitch {
                    attemptReopen(newVideoId: newId)
                }
                // Drive the opt-in cover bridge from the resulting phase (open / close / host-swap
                // auto-restore / internal switch all change `video?.id`). Placed at the TAIL so a
                // just-applied auto-restore (inside `attemptReopen`) is already reflected.
                syncWidgetCover()
            }
            // A host's OPEN INTENT (e.g. re-tapping the SAME carousel card while it's already
            // floating) does NOT change `video?.id` — the `onChange` above never fires for it, so
            // `shouldReopenOnVideoChange` never gets re-evaluated and the floating card is stuck
            // (縮小後點回同一支影片無反應, `ios-collapsible-player-reopen-same-video-fix`). This
            // independent trigger, keyed on a host-incremented counter instead of the video id,
            // re-evaluates reopen on every open intent regardless of whether the id actually
            // changed. Bypasses the `isInternalSwitch` latch entirely: `openSignal` changing never
            // touches `video?.id`, so there is no "was this id change caused by us" question here.
            .onChange(of: openSignal) { _ in
                attemptReopen(newVideoId: video?.id)
                syncWidgetCover()
            }
            // full ⇄ floating phase flips (minimize / restore-tap) drive the cover bridge too.
            .onChange(of: isMinimized) { _ in syncWidgetCover() }
            // First mount: `.onChange` never fires for an initial value, so seed the cover state
            // for "host mounts the presenter already carrying a non-nil video → open full-screen".
            .onAppear { syncWidgetCover() }
            // Presenter removed while covered (`.full`): release the cover so the home previews are
            // NOT left permanently paused (important edge case — the bridge is a stateful level).
            .onDisappear { LivebuyWidgetVisibility.setWidgetsCovered(false) }
    }

    /// Drive the opt-in `LivebuyWidgetVisibility` cover bridge from the CURRENT presentation phase:
    /// `covered ⟺ .full` (`presenterWidgetCovered`). Called from every phase-affecting hook
    /// (`onAppear` / `onChange(of: isMinimized)` / the tail of `onChange(of: video?.id)`). The
    /// presenter is the SINGLE owner of this call — it is the only place that knows the
    /// full/floating/closed phase (`isMinimized` is private `@State`, invisible to the host), so no
    /// host wiring is needed. `setWidgetsCovered` is edge-triggered (same value → no-op), so being
    /// called from several hooks (and re-entrantly via `withAnimation` state writes) is safe and
    /// never churns; the settled invariant is `covered == (video != nil && !isMinimized)`.
    private func syncWidgetCover() {
        LivebuyWidgetVisibility.setWidgetsCovered(
            presenterWidgetCovered(hasVideo: video != nil, isMinimized: isMinimized))
    }

    /// Re-evaluates whether the presenter should end floating and re-present full-screen for
    /// `newVideoId`, shared by BOTH reopen triggers — `onChange(of: video?.id)` (a host-driven id
    /// CHANGE) and `onChange(of: openSignal)` (a host's open INTENT that may target the SAME id,
    /// `ios-collapsible-player-reopen-same-video-fix`).
    ///
    /// Calls `shouldReopenOnVideoChange` DIRECTLY — NOT `shouldAutoRestoreOnBindingChange`. That
    /// wrapper's ONLY job is disambiguating an in-player switch WE caused from a host-driven id
    /// change (D-2), which is irrelevant here: `openSignal` changing never touches `video?.id`, so
    /// there is no "was this id change caused by us" question to ask on that path, and the
    /// `video?.id` caller already resolved that question itself (consuming `isInternalSwitch`)
    /// BEFORE deciding whether to call this at all.
    ///
    /// Deliberately takes ONLY `newVideoId` — no `isInternalSwitch` parameter — so the latch stays
    /// a `video?.id`-onChange-local concern and cannot leak into the `openSignal` path (design.md
    /// Decision 1 / Risk).
    private func attemptReopen(newVideoId: String?) {
        guard shouldReopenOnVideoChange(newVideoId: newVideoId, isMinimized: isMinimized) else {
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            isMinimized = false
        }
        committedOffset = .zero
        dragTranslation = .zero
    }

    /// The KEEP-ALIVE full player overlay (issue 5). Mounted whenever a session exists
    /// (`video != nil`) — it is NOT torn down on minimize (that was the `fullScreenCover`
    /// teardown that restarted playback). Minimize only hides it: `opacity 0` (invisible behind
    /// the floating card) + `allowsHitTesting(false)` (so the host content behind stays
    /// interactive). Because the mounted `LivebuyPlayer.videoId` is unchanged across
    /// minimize/restore, SwiftUI keeps the SAME player VC alive → playback continues and restore
    /// is a resume. A new bound video id (auto-restore) still drives an in-place `load`.
    @ViewBuilder
    private var playerLayer: some View {
        if let v = video {
            LivebuyPlayer(videoId: v.id, config: composedConfig)
                .ignoresSafeArea()
                .modifier(LBWideScreenStatusBarHidden(active: !isMinimized))
                .opacity(isMinimized ? 0 : 1)
                .allowsHitTesting(!isMinimized)
        }
    }

    /// The host config with `onMinimize` / `onDismiss` taken over by the presenter; all
    /// other seams pass through.
    private var composedConfig: LivebuyPlayerConfig {
        var c = config
        // Minimize → collapse to the floating preview (dismiss full, keep the session) — UNLESS
        // `enableDirectCloseButton` resolves `true` (`rb-ios-player-direct-close-button`), in
        // which case the top-right button is showing the "close" icon instead (see
        // `PlayerShellModel.showCloseIcon`, resolved by the SAME pure function in
        // `LivebuyPlayer.buildModels()`) and tapping it MUST go straight through the exact same
        // close path as the floating card's own close button (`closeSession()`, including the
        // close-grace-period bridge) — `isMinimized` is NEVER set `true` on this path.
        c.onMinimize = {
            if resolvedEnableDirectCloseButton(
                configValue: config.enableDirectCloseButton,
                globalValue: Livebuy.shared?.enableDirectCloseButton ?? false) {
                withAnimation { closeSession() }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { isMinimized = true }
            }
        }
        // Fatal moment dismiss (end-screen close / unrecoverable error close) → close all.
        // Reset the floating drag offset so the next session re-opens at the default corner.
        // Routed through `closeSession()` (rb-ios-live-entry-close-grace-period) — see its doc
        // for why this counts as a genuine user-close for the sibling `LivebuyLiveEntry`'s
        // close-grace bridge, and why existing behavior here is unchanged.
        c.onDismiss = { _ in closeSession() }
        // In-player in-place switch (swipe / hot-pick / watch-next) → re-bind `video` to the
        // SWITCHED video as the REAL item the container resolved (id + REAL `cover` / `title`
        // from the adjacency nav / hot / next item that drove the switch), so the floating
        // preview card shows the switched video's REAL thumbnail — NOT a placeholder. Without
        // this the binding stays on the ENTRY video: the keep-alive player gets reloaded back to
        // it on the next re-render (`updateUIViewController` cover-guard mismatch) and the floating
        // card shows the wrong (entry) thumbnail. The container fires this on every in-place switch
        // (alongside the host's id-only `config.onVideoSwitched`, which passes through unchanged).
        // Latch `isInternalSwitch` so `onChange(of: video?.id)` keeps the current minimize/full
        // phase instead of treating it as a host-driven swap (D-2). Guard `item.id != current` so a
        // same-id no-op neither re-binds nor leaks the latch (onChange wouldn't fire to clear it).
        // Keep-alive does NOT double-load: `LivebuyPlayer`'s coordinator already set its cover/
        // current id to the new id before firing this, so the new `videoId` prop makes
        // `updateUIViewController`'s cover-guard a no-op (D-4).
        c.onVideoSwitchedItem = { item in
            // rb-ios-collapsible-player-switched-item-chain-not-overwrite: forward to the HOST's own
            // original `onVideoSwitchedItem` (if any) FIRST — unconditionally, before the internal
            // guard below — so a host that also wires this seam (e.g. its own analytics, or a session
            // mirror like RN / Flutter's equivalent seam already lets a host do) is never silently
            // dropped. This presenter used to OVERWRITE `c.onVideoSwitchedItem` entirely, discarding
            // whatever `config.onVideoSwitchedItem` the host set.
            config.onVideoSwitchedItem?(item)
            guard item.id != video?.id else { return }
            isInternalSwitch = true
            video = item
        }
        // Authoritative live-status mirror (rb-ios-floating-card-live-status-sync): corrects
        // `isVideoLive` whenever the CURRENTLY SHOWN video's real live status changes — fixing
        // the switch-time `onVideoSwitchedItem` guess once the real post-switch channel data
        // loads (e.g. live→VOD no longer stays permanently stuck showing LIVE). Fully owned by
        // the presenter, same as `onMinimize` / `onDismiss` / `onVideoSwitchedItem` above.
        c.onLiveStatusChange = { live in isVideoLive = live }
        return c
    }

    /// The DEFAULT resting bottom-right (or bottom-left, see `resolvedPosition`) padding of the
    /// floating card — used whenever a host does not inject `inset` (see `resolvedInset`). The
    /// bottom-right value matches the historical anchor — keeps the default position
    /// pixel-identical so snapshot baselines are unchanged.
    private static let floatingInset = CGSize(width: 12, height: 24)

    /// The normalized resting corner — the **only** place `LBFloatingEntryPosition.normalized(_:)`
    /// is called from this type. `floatingPreviewLayer` / `floatingCard(_:)` / `dragGesture(...)`
    /// MUST read this computed property rather than comparing `position` (the raw string) directly.
    private var resolvedPosition: LBFloatingEntryPosition { .normalized(position) }

    /// The resolved floating-card inset: the host-injected `inset`, else the existing hardcoded
    /// `Self.floatingInset`. `floatingCard(_:)` / `dragGesture(...)` MUST read this computed
    /// property rather than `Self.floatingInset` directly — mirrors `resolvedPosition` for
    /// `position`. rb-ios-collapsible-player-floating-inset.
    private var resolvedInset: CGSize { inset ?? Self.floatingInset }

    /// Test-only read window (internal-testability; NOT public, host apps never see this): lets a
    /// unit test read the resolved resting corner off a freshly-constructed presenter without
    /// mounting SwiftUI — the same shape as `LivebuyLiveEntry.appearedForTesting`.
    var resolvedPositionForTesting: LBFloatingEntryPosition { resolvedPosition }

    /// Test-only read window (internal-testability; NOT public, host apps never see this): lets a
    /// unit test read the resolved resting inset off a freshly-constructed presenter without
    /// mounting SwiftUI — the same shape as `resolvedPositionForTesting` above.
    /// rb-ios-collapsible-player-floating-inset.
    var resolvedInsetForTesting: CGSize { resolvedInset }

    /// Test-only read window (internal-testability; NOT public, host apps never see this): lets a
    /// unit test read the composed config (with the presenter's internal seam overrides applied) off
    /// a freshly-constructed presenter WITHOUT mounting SwiftUI — same shape as
    /// `resolvedPositionForTesting` above. `composedConfig` itself needs no live render pass to build
    /// (it only CAPTURES `self` in closures; nothing inside it is evaluated until a returned closure
    /// is actually invoked), so a test can construct a presenter directly, read this, invoke one of
    /// the returned closures (e.g. `onVideoSwitchedItem`) itself, and assert on the result — this is
    /// how `rb-ios-collapsible-player-switched-item-chain-not-overwrite` proves the
    /// `onVideoSwitchedItem` chain-vs-override behavior without needing the full
    /// `LivebuyPlayerViewController` / network pipeline that a real in-place switch would otherwise
    /// require.
    var composedConfigForTesting: LivebuyPlayerConfig { composedConfig }

    /// Full-bleed layer that anchors the floating preview card at the `resolvedPosition` corner
    /// and applies the (clamped) drag offset. A `GeometryReader` provides the container size for
    /// clamping.
    @ViewBuilder
    private var floatingPreviewLayer: some View {
        if isMinimized, let v = video {
            GeometryReader { geo in
                floatingCard(v)
                    .offset(
                        x: committedOffset.width + dragTranslation.width,
                        y: committedOffset.height + dragTranslation.height)
                    // Anchor the card at the resolved resting corner; the offset moves it from
                    // that resting spot.
                    .frame(
                        maxWidth: .infinity, maxHeight: .infinity,
                        alignment: resolvedPosition == .leftBottom ? .bottomLeading : .bottomTrailing)
                    // `.highPriorityGesture` (NOT `.simultaneousGesture`): once the drag is
                    // RECOGNIZED (movement ≥ `minimumDistance: 8`) it OWNS the touch sequence, so
                    // releasing after a reposition does NOT also fire the card's restore tap / the
                    // close button (issue 4: drag used to trigger the tap). A sub-threshold touch
                    // (< 8pt) fails the drag and falls through to the card's tap (restore) / close —
                    // so taps still work, the drag just no longer leaks into them.
                    .highPriorityGesture(dragGesture(containerSize: geo.size))
            }
        }
    }

    /// The minimized floating preview card itself, composed via the design (default
    /// `MinimalDesign` → `FloatingWidgetView`), reusing the SAME design as the full-screen
    /// player (`config.design`, passed through by `composedConfig`) so the card matches.
    /// Measures its own size into `floatingCardSize` (for drag clamping).
    private func floatingCard(_ v: LBVideoItem) -> some View {
        // The card's LIVE/VOD badge reads the AUTHORITATIVE `isVideoLive` mirror (not `v`'s own
        // possibly-stale switch-time `liveStatus` guess) — cover / title / preview / goods still
        // come from `v` unchanged (rb-ios-floating-card-live-status-sync).
        let displayVideo = floatingCardDisplayItem(v, isLive: isVideoLive)
        let context = FloatingCardContext(
            video: displayVideo,
            theme: resolvedTheme,
            live: true,
            onTap: { _ in
                // Restore the full player: a keep-alive RESUME, NOT a fresh load / sheet
                // re-present. The same mounted player VC (never torn down on minimize) just
                // flips back from `opacity 0` / hitTesting off to visible — playback continues
                // uninterrupted, nothing reloads (see the keep-alive doc on `playerLayer`). The
                // floating card is a minimized representation, not OS PiP.
                withAnimation { isMinimized = false }
            },
            onClose: {
                // Close everything. Routed through `closeSession()`
                // (rb-ios-live-entry-close-grace-period) — this is the exact user-reported
                // scenario (shrink the live player to a floating card, tap its close button).
                withAnimation { closeSession() }
            })
        return config.design.floatingPlayerCard(context)
            .padding(resolvedPosition == .leftBottom ? .leading : .trailing, resolvedInset.width)
            .padding(.bottom, resolvedInset.height)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: FloatingCardSizeKey.self, value: proxy.size)
                })
            .onPreferenceChange(FloatingCardSizeKey.self) { floatingCardSize = $0 }
            .transition(.scale.combined(with: .opacity))
    }

    /// Drag-to-reposition gesture for the floating card. A non-zero `minimumDistance` keeps
    /// short touches as taps (tap → restore; the close button → close), so dragging does NOT
    /// swallow the card's own `Button` interactions (attached via `.simultaneousGesture`).
    /// On end the accumulated offset is clamped so the card stays on-screen.
    private func dragGesture(containerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                dragTranslation = value.translation
            }
            .onEnded { value in
                committedOffset = clampFloatingOffset(
                    committed: committedOffset,
                    translation: value.translation,
                    cardSize: floatingCardSize,
                    containerSize: containerSize,
                    inset: resolvedInset,
                    position: resolvedPosition)
                dragTranslation = .zero
            }
    }

    /// Closes the whole session — the shared body of BOTH genuine user-close paths:
    /// `composedConfig.onDismiss` (full-screen fatal-moment dismiss: end-screen close /
    /// unrecoverable error close / swipe-nav-close-on-empty) and `floatingCard(_:)`'s close
    /// button (the floating minimized card's own X — the exact scenario the user reported:
    /// shrink the live player to a floating card, tap its close button). Both are "the user
    /// ends this playback session"; `onMinimize` (collapse) and the floating card's `onTap`
    /// (tap-to-restore) are NOT — neither calls this.
    ///
    /// Existing behavior is UNCHANGED (only extracted, not modified): notify the host
    /// (`video = nil`), reset the floating card's drag offset, and reset `isMinimized` so the
    /// next session re-opens full-screen at the default corner. (iOS never needed the Android
    /// `rb-android-collapsible-player-close-no-reflash` carve-out that leaves `isMinimized`
    /// untouched — `video` here is a plain `@Binding`, so `video = nil` takes effect
    /// synchronously in the same SwiftUI transaction; there is no asynchronous host-relay
    /// window in which a stale non-nil `video` could misread a still-`true` `isMinimized` as
    /// "should be full-screen" and flash the full player back — the bug Android's carve-out
    /// exists to avoid.)
    ///
    /// ADDS exactly one thing (`rb-ios-live-entry-close-grace-period`): records "now" into the
    /// shared `LivebuyLiveEntryCloseGate` so the sibling drop-in `LivebuyLiveEntry` (which only
    /// mounts once this presenter's session is gone, i.e. `video == nil`) can hold off popping
    /// back up for a brief SDK-internal grace period instead of appearing to not have closed at
    /// all. This has no effect on this presenter's own behavior — `LivebuyLiveEntry` is a
    /// separate component and never reads this presenter's state.
    ///
    /// Callers decide their own animation wrapping (unchanged): `composedConfig.onDismiss` calls
    /// this bare; `floatingCard(_:)`'s close button wraps it in `withAnimation` — both exactly as
    /// before this extraction.
    private func closeSession() {
        LivebuyLiveEntryCloseGate.shared.recordClosedNow()
        video = nil
        isMinimized = false
        committedOffset = .zero
        dragTranslation = .zero
    }

    /// The floating card's theme: the explicit override, else the resolved
    /// `host options > sdkConfig.theme > minimal palette` (same resolver `LivebuyPlayer` uses).
    private var resolvedTheme: ReferenceUITheme {
        themeOverride
            ?? ReferenceUIThemeResolver.resolve(
                coreTheme: (try? Livebuy.sdkConfig())?.theme,
                hostOptions: nil)
    }
}

/// Measures the rendered floating card size so the drag offset can be clamped on-screen.
private struct FloatingCardSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

public extension View {
    /// Present the turnkey `LivebuyPlayer` full-screen for the bound `video`, with a
    /// built-in minimize→floating preview (`FloatingWidgetView`, resting corner defaults to
    /// bottom-right and is switchable via `position`; the resting inset from that corner
    /// defaults to `CGSize(width: 12, height: 24)` and is overridable via `inset`). ONE line:
    ///
    ///     someHostView.livebuyPlayer(video: $presentedVideo, config: cfg)
    ///
    /// `video` non-nil → present full-screen; minimize collapses to the floating card;
    /// tapping it restores; closing it (or a fatal moment dismiss) clears `video`.
    ///
    /// The presenter OWNS `config.onMinimize` / `config.onDismiss` (the collapse / clear);
    /// every other `LivebuyPlayerConfig` seam passes through. A host that needs custom
    /// minimize / dismiss should use the raw `LivebuyPlayer` view instead.
    ///
    /// `video` carries the `LBVideoItem` so the floating card can show its thumbnail; a host
    /// with only a video id passes `LBVideoItem.demo(id: theId, live: true)`.
    ///
    /// NOTE: restoring from the floating preview is a keep-alive RESUME — the same mounted
    /// player VC stays alive across minimize/restore, so playback continues uninterrupted; it is
    /// NOT a fresh `load` / re-present. The floating card is a minimized card representation,
    /// not OS PiP.
    ///
    /// `position` is the **raw** wire value the host reads from `POST /sdk/config`'s
    /// `data.extensions.floating_setting.position` (`"left_bottom"` / `"right_bottom"`) and
    /// passes straight through — DEFAULT `nil` normalizes to the existing bottom-right resting
    /// corner, so existing call sites need zero changes. This SDK does not read `sdkConfig`
    /// itself (rb-ios-floating-widget-position); see `LivebuyPlayerPresenter.position`.
    ///
    /// `inset` is an optional host STYLING preference for the floating card's resting distance
    /// from its anchored edges (e.g. to clear the host's own tab bar) — NOT a backend wire value
    /// (`floating_setting` has no inset sub-field). DEFAULT `nil` falls back to the existing
    /// hardcoded `CGSize(width: 12, height: 24)`, so existing call sites need zero changes
    /// (rb-ios-collapsible-player-floating-inset); see `LivebuyPlayerPresenter.inset`.
    ///
    /// `openSignal` is an optional host-incremented counter marking an "open intent" (e.g. a
    /// carousel tap), independent of whether the target video's `id` actually differs from the
    /// one already bound (`ios-collapsible-player-reopen-same-video-fix`). Pass a value that
    /// increments on EVERY open attempt (including re-opening the SAME video while it is
    /// floating) so the presenter reliably reopens even when `video`'s `id` doesn't change.
    /// DEFAULT `0` — a host that never passes it keeps existing behaviour byte-for-byte
    /// unchanged (re-tapping the same floating video stays a silent no-op, as before this
    /// parameter existed); see `LivebuyPlayerPresenter.openSignal`.
    func livebuyPlayer(
        video: Binding<LBVideoItem?>,
        config: LivebuyPlayerConfig = LivebuyPlayerConfig(),
        theme: ReferenceUITheme? = nil,
        position: String? = nil,
        inset: CGSize? = nil,
        openSignal: Int = 0
    ) -> some View {
        modifier(LivebuyPlayerPresenter(
            video: video, config: config, themeOverride: theme, position: position, inset: inset,
            openSignal: openSignal))
    }
}
