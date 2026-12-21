import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - CarouselView — family-5 widget surface 1 (LBPCarousel, horizontal card row)
//
// Spec: `reference-ui-rendering/spec.md` (family-5 widget surfaces).
// Design: rb-ios-widget design.md §"渲染計畫" +
//          `design/templates/minimal/widgets.jsx` `LBPCarousel` (lines 163-248).
//
// The first of the four family-5 widget surfaces composed by `WidgetOverlayView`
// (selected when `model.mode == .carousel`). It reproduces `LBPCarousel`'s
// structure:
//
//   • a HEADER ROW (widgets.jsx 208-219): the section `title` (heavy) with an
//     optional `subtitle` (dim) on the leading side, and a「查看更多 ›」accent link
//     on the trailing side — only shown when `title` or `subtitle` is non-empty,
//   • a horizontal ROW of `CarouselCardView`s (widgets.jsx 220-245) built from
//     `model.videos`.
//
// ⚠️ The design's row is HORIZONTALLY SCROLLABLE (`overflowX: 'auto'`, drag-to
// -scroll). The reference-ui snapshot path uses `ImageRenderer`, which renders
// `ScrollView` / `Lazy*` containers BLANK (the verified family-3 lesson). So this
// surface lays a FIXED SMALL SET (first `maxCards`) of cards in a PLAIN `HStack`
// (NO ScrollView / Lazy*). The real horizontal scroll / "查看更多" navigation is a
// HOST concern — the「查看更多 ›」link and each card tap forward via the host-wired
// `onTapVideo` exit (the design wires the header link to the same item / list
// navigation the host owns; here the link forwards `videos.first` as the「查看更多」
// proxy when available — see `header`). This layer NEVER scrolls / paginates
// / opens the player itself.
//
// HOST-SCROLL DECOMPOSITION (rb-ios-widget-host-scroll): the header and the card
// strip are extracted as the public sub-surfaces `CarouselHeaderView` /
// `CarouselRowView`, which THIS view recomposes (single pixel source). A host that
// wants the design's real horizontal scroll keeps the header FIXED and wraps ONLY
// the strip in its own scroll container:
//
//   VStack(alignment: .leading, spacing: 0) {
//       CarouselHeaderView(theme: theme, title: "精選影片", onSeeMore: { ... })
//       ScrollView(.horizontal, showsIndicators: false) {     // host-owned
//           CarouselRowView(model: model, theme: theme, live: true,
//                           onTapVideo: { ... })               // ALL videos
//       }
//   }
//
// This default surface keeps the pre-decomposition windowed/clipped 4-card
// rendering byte-identical (existing baselines unchanged).
//
// CARD REUSE: every card is the SHARED `CarouselCardView` primitive (the family-5
// `LBPCarouselCard`) — this surface MUST NOT re-draw a card from scratch. The card
// owns the 9:16 thumbnail placeholder + LIVE / VOD kind badge + product overlay +
// title; this surface only arranges a row of them under a header.
//
// One-way data flow: this surface reads ONLY its passed-in `model` (the read-only
// `videos` mirror + the two embed colors) and the `title` / `subtitle` /
// `cardWidth` inputs; it never reaches back into `DefaultWidgetTemplate` and holds
// NO second copy of state. It renders correctly with `onTapVideo` nil (so demo /
// snapshot tests construct it action-free).
//
// EMBED COLORS (rb-ios-widget-embed-colors, background painting added by
// rb-ios-carousel-bgcolor): this IS one of the three widget surfaces that
// interpret `widgetColor` / `widgetBgcolor` — see the `theme` computed property
// below, which overlays them onto the caller-supplied `resolvedTheme` via
// `ReferenceUIWidgetEmbedTheme.derive`. The scope is strictly this surface:
// `ReferenceUIThemeResolver` still never sees these two values, and the player /
// sheets / floating widget keep the underived theme. `widget_color` is visible
// here (the header title / subtitle / footer read `theme.text`); `widget_bgcolor`
// is ALSO visible — the root `VStack` paints `theme.background`, mirroring
// `VideoShopGridView`'s existing `.background(theme.background)`.
//
// iOS-14-safe SwiftUI only. `VStack` / `HStack` / `Text` / `Button` /
// `Image(systemName:)` / `.kerning` are all iOS-13+. NO `AsyncImage` / `.task` /
// `ScrollView` / `Lazy*` / `.foregroundStyle` / `.tint`.

/// The family-5 `LBPCarousel` surface: a header row (title + optional subtitle +
/// 「查看更多 ›」accent link) above a PLAIN `HStack` of a FIXED SMALL set of shared
/// `CarouselCardView`s built from `model.videos`. Card tap (and the「查看更多」link)
/// forward via the host-wired `onTapVideo` exit; this layer never scrolls /
/// paginates / opens the player itself.
public struct CarouselView: View {
    /// Observed so a runtime language switch re-renders this view's localized copy
    /// (`rb-ios-i18n-string-table`; see `ReferenceUILanguage`).
    @ObservedObject var l10n = ReferenceUILanguage.shared

    /// The read-only widget content snapshot. This surface binds ONLY `videos`
    /// (the card-row source). Observed so a live template update re-renders.
    @ObservedObject public var model: WidgetModel

    /// The theme AS SUPPLIED by the caller (`ReferenceUIThemeResolver` output),
    /// before this surface overlays the `/sdk/widget` embed colors. Read `theme`,
    /// not this — every paint site goes through the derived value.
    private let resolvedTheme: ReferenceUITheme

    /// The theme this surface actually paints with. The header title uses
    /// `theme.text`, the subtitle a dim variant, and the「查看更多 ›」link
    /// `theme.accent`.
    ///
    /// Derived per render from `resolvedTheme` + the model's `widgetColor` /
    /// `widgetBgcolor` (`widget-embed-colors`). Computed rather than stored so a
    /// live `/sdk/widget` update re-derives; when nothing is configured this is
    /// EQUAL to `resolvedTheme`, keeping existing snapshots byte-identical.
    public var theme: ReferenceUITheme {
        ReferenceUIWidgetEmbedTheme.applyHostOverride(
            to: ReferenceUIWidgetEmbedTheme.derive(from: resolvedTheme,
                                                   widgetColor: model.widgetColor,
                                                   widgetBgcolor: model.widgetBgcolor),
            textHex: widgetTextColor,
            backgroundHex: widgetBackgroundColor)
    }

    /// Section title (heavy, leading). Defaults to the design's「精選影片」. An empty
    /// title AND a nil subtitle hide the entire header row (mirrors widgets.jsx 208).
    public let title: String

    /// Optional section subtitle (dim, below the title). nil → no subtitle line.
    public let subtitle: String?

    /// Card width (pt) forwarded to every `CarouselCardView`. Defaults to the
    /// design's `132`; the 9:16 height is derived by the card.
    public let cardWidth: CGFloat

    /// Runtime media gate forwarded to every `CarouselCardView`. `false` (default —
    /// demo / snapshot) → placeholder thumbnails (baselines unchanged); `true` (host
    /// runtime) → cards render `preview → cover → placeholder`.
    public let live: Bool

    /// Host's explicit widget text color (6-digit hex), applied AFTER the `/sdk/widget`
    /// derivation (`widget-embed-colors` host override). nil / unparseable → ignored.
    public let widgetTextColor: String?

    /// Host's explicit widget background color (6-digit hex); same semantics as
    /// `widgetTextColor`. No transparent option.
    public let widgetBackgroundColor: String?

    /// Card tap (and the「查看更多」header link proxy) → host-wired exit
    /// (`onTapVideo(item)` → host → core open player for `item.id` / list nav). nil
    /// for demo / snapshot instances — the row is inert. This layer NEVER opens the
    /// player / scrolls / paginates itself.
    private let onTapVideo: ((LBVideoItem) -> Void)?

    public init(
        model: WidgetModel,
        theme: ReferenceUITheme,
        title: String = CarouselHeaderView.defaultTitle,
        subtitle: String? = nil,
        cardWidth: CGFloat = 132,
        live: Bool = false,
        widgetTextColor: String? = nil,
        widgetBackgroundColor: String? = nil,
        onTapVideo: ((LBVideoItem) -> Void)? = nil
    ) {
        self.model = model
        self.resolvedTheme = theme
        self.title = title
        self.subtitle = subtitle
        self.cardWidth = cardWidth
        self.live = live
        self.widgetTextColor = widgetTextColor
        self.widgetBackgroundColor = widgetBackgroundColor
        self.onTapVideo = onTapVideo
    }

    /// Whether the header row shows — `title` non-empty OR a `subtitle` exists
    /// (mirrors `LBPCarousel`'s `(title || subtitle) && (...)`, widgets.jsx 208).
    private var showsHeader: Bool {
        !title.isEmpty || (subtitle?.isEmpty == false)
    }

    @ViewBuilder
    public var body: some View {
        // rb-ios-widget-loading-placeholder — three-way display state (design D4):
        // CONFIRMED EMPTY (not loading, no cards) hides the WHOLE surface, header included
        // (mirrors widgets.jsx `!loading && items.length === 0 → return null`; replaces the
        // old text-row `emptyRow`). LOADING keeps the header and swaps the card row for a
        // placeholder (`cardRow` below); CONTENT is the existing unchanged rendering.
        switch WidgetSurfaceDisplayState.resolve(isLoading: model.isLoading, hasCards: !cards.isEmpty) {
        case .empty:
            EmptyView()
        case .loading, .content:
            VStack(alignment: .leading, spacing: 0) {
                if showsHeader {
                    header
                }
                cardRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.background)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(LBAccessibilityID.widgetCarousel)
        }
    }

    // MARK: - Header row (title + subtitle + 查看更多 ›)
    //
    // Recomposes the extracted `CarouselHeaderView` sub-surface (single pixel
    // source — rb-ios-widget-host-scroll D1; pixels live in the sub-surface, this
    // surface never draws the header twice). `onSeeMore` keeps the pre-decomposition
    // behavior: a host-wired `onTapVideo(videos.first)` see-all proxy when a video
    // exists (the host owns the actual list navigation), inert when `videos` is
    // empty.

    private var header: some View {
        CarouselHeaderView(
            theme: theme,
            title: title,
            subtitle: subtitle,
            onSeeMore: { if let first = model.videos.first { onTapVideo?(first) } })
    }

    // MARK: - Card row (PLAIN HStack of shared CarouselCardViews)
    //
    // Mirrors `LBPCarousel`'s scroller (widgets.jsx 220-245): a horizontal row of
    // `LBPCarouselCard`s with a 12pt gap. The design scrolls horizontally; this
    // surface renders a FIXED SMALL set in a PLAIN `HStack` (NEVER lazy / scroll —
    // the `ImageRenderer` blank-render trap). The real scroll / "查看更多" is a host
    // concern forwarded via `onTapVideo`.

    @ViewBuilder
    private var cardRow: some View {
        if model.isLoading {
            loadingRow
        } else {
            cardWindow
                .padding(.bottom, 6)
        }
    }

    /// A width-following window that LEFT-anchors the (intentionally over-wide) card
    /// strip and CLIPS the overflow to a peek. A `.hidden()` single card sets the
    /// window height to exactly one card's height; `.frame(maxWidth: .infinity)`
    /// makes the window follow the proposed (host) width instead of the strip's
    /// intrinsic width — the fixed-width cards have a hard MIN width, so a plain
    /// `HStack` would otherwise widen the parent `VStack` to the full strip width and
    /// push the header's「查看更多」link off the trailing edge. The window keeps the
    /// header full-width and stops the row from overdrawing the host's surrounding
    /// content. The strip itself is the extracted `CarouselRowView` sub-surface
    /// (single pixel source — rb-ios-widget-host-scroll D1) with the SAME windowed
    /// parameters as before the decomposition (`maxCards` 4, leading 16, trailing 0
    /// — the window clips the trailing edge anyway), so the default rendering stays
    /// byte-identical. A host that wants REAL horizontal scroll composes
    /// `CarouselHeaderView` + its own `ScrollView(.horizontal) { CarouselRowView }`
    /// instead — NEVER a `ScrollView` / `Lazy*` in here (the `ImageRenderer`
    /// blank-render trap). `.overlay(_:alignment:)` / `.fixedSize` / `.hidden` are
    /// all iOS-13+.
    private var cardWindow: some View {
        // The MEASURING card must carry the SAME `product_card` value as the real
        // cards in the strip below: in `below` mode a card is `belowRowHeight` + the
        // stack spacing taller, and a measuring card left on `inside` would size the
        // window too short and clip the product row (rb-ios-widget-product-card-modes).
        CarouselCardView(item: cards[0], theme: theme, width: cardWidth,
                         productCard: model.productCard)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(
                CarouselRowView(
                    model: model,
                    theme: theme,
                    cardWidth: cardWidth,
                    live: live,
                    leadingPadding: 16,
                    trailingPadding: 0,
                    maxCards: Self.maxCards,
                    onTapVideo: onTapVideo),
                alignment: .leading
            )
            .clipped()
    }

    /// The FIXED SMALL set actually rendered (first `maxCards`), so the PLAIN
    /// `HStack` stays bounded and snapshot-stable (the design's horizontal scroll
    /// shows the rest — a host concern, not rendered here).
    private var cards: [LBVideoItem] {
        Array(model.videos.prefix(Self.maxCards))
    }

    /// LOADING placeholder row (rb-ios-widget-loading-placeholder, design D3): a `.hidden()`
    /// real `CarouselCardView` sizes the row to the SAME height as a real card — the SAME
    /// sizer technique `cardWindow` already uses below, never a hardcoded pixel constant — with
    /// a centered `LoadingMarkAnimationView` overlay (the existing reference-ui brand
    /// PNG-sequence loader, already used by `StartScreenView`; reused as-is, no new spinner).
    private var loadingRow: some View {
        CarouselCardView(item: Self.sizingCard, theme: theme, width: cardWidth,
                         productCard: model.productCard)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .center)
            .overlay(LoadingMarkAnimationView())
            .padding(.bottom, 6)
    }

    /// A fixed deterministic `LBVideoItem` used ONLY to size `loadingRow`'s hidden sizer card
    /// — never displayed (the card is `.hidden()`). `productCard` still governs whether the
    /// sizer includes the `below`-mode product row, so the loading placeholder's height stays
    /// correct across all three `product_card` display modes.
    private static let sizingCard = LBVideoItem.demo(id: "carousel-loading-sizer")

    // MARK: - Fixed presentation constants

    /// FIXED SMALL card cap — a PLAIN `HStack` of a bounded N (NEVER lazy / scroll).
    /// At `cardWidth` 132 + 12 gap, ~2.5 cards fit a 393pt frame; 4 keeps the
    /// snapshot row bounded while exercising the off-edge overflow visually.
    static let maxCards = 4

    // MARK: - Localized copy (reference-ui string table, `ReferenceUIStrings`)
    //
    // 「查看更多 ›」moved to `CarouselHeaderView.seeMoreLabel` with the header
    // decomposition (rb-ios-widget-host-scroll). The former「目前沒有影片」empty-state text
    // row (`emptyLabel` / `emptyRow`) is REMOVED (rb-ios-widget-loading-placeholder) — a
    // confirmed-empty list now hides the whole surface (see `body` / `DisplayState`) instead
    // of showing a text row.
}

// MARK: - Deterministic demo seed (previews + snapshot tests)
//
// A deterministic `WidgetModel` (carousel mode) whose `videos` reuse the SHARED
// `LBVideoItem.demo(...)` fixtures from `CarouselCardView.swift`, so the carousel
// surface's preview / snapshot render a stable, consistent row without a live
// widget. The surface agents share these fixtures for cross-surface consistency.

public extension CarouselView {

    /// A deterministic carousel-mode `WidgetModel`: a small fixed set of demo
    /// videos (a LIVE card + VOD cards, some with a product overlay) so the row
    /// exercises both kind badges + the product overlay in one frame.
    static func demoModel() -> WidgetModel {
        WidgetModel(
            videos: [
                .demo(id: "carousel-1", title: "早春保養 LIVE", live: true, goods: .demo()),
                .demo(id: "carousel-2", title: "週五美妝直播・新品開箱", duration: 754, goods: .demo()),
                .demo(id: "carousel-3", title: "夏日新品開箱", duration: 312,
                      goods: .demo(name: "保濕妝前乳", price: "520")),
                .demo(id: "carousel-4", title: "彩妝師示範教學", duration: 728, goods: nil),
            ],
            mode: .carousel)
    }
}

#if DEBUG
struct CarouselView_Previews: PreviewProvider {
    static var previews: some View {
        let theme = ReferenceUIThemePalette.minimal
        Group {
            // Header (title + subtitle + 查看更多) + a row of mixed-kind cards.
            CarouselView(
                model: CarouselView.demoModel(),
                theme: theme,
                title: "精選影片",
                subtitle: "本週最熱門的直播與影片")
                .previewDisplayName("carousel · header + row")

            // Title only (no subtitle) — header still shows the 查看更多 link.
            CarouselView(
                model: CarouselView.demoModel(),
                theme: theme,
                title: "精選影片")
                .previewDisplayName("carousel · title only")
        }
        .frame(width: 393, height: 340)
        .background(theme.background)
        .previewLayout(.sizeThatFits)
    }
}
#endif
