import SwiftUI
import LivebuySDK
import LivebuyUI

// MARK: - ScrollableCarouselView — family-5 wrapper tier (drop-in scrolling carousel)
//
// Spec: `reference-ui-rendering/spec.md` (wrapper 子層 — 零新像素、drop-in 可捲 widget).
// Design: rb-ios-widget-scroll-wrappers design.md D1 +
//          `design/templates/minimal/widgets.jsx` `LBPCarousel` (`overflowX: auto`).
//
// The DROP-IN scrolling carousel a host actually uses (user decision 2026-06-10:
// 「要讓 host app 可以簡單的使用 SDK」). Place it, wire two closures, done:
//
//   ScrollableCarouselView(
//       model: widgetModel,                       // from widgetTemplate
//       theme: theme,
//       onSeeMore: { /* host list navigation */ },
//       onTapVideo: { item in /* host opens player for item.id */ })
//
// It owns the composition recipe the host would otherwise need to know:
// `CarouselHeaderView` stays FIXED above a wrapper-owned horizontal `ScrollView`
// around `CarouselRowView` rendering ALL `model.videos` (the design's
// `overflowX: auto` strip — the header must never live inside the scroll
// container or it scrolls away with the cards).
//
// WRAPPER TIER RULES (the narrowed no-ScrollView invariant):
//   • This tier MAY own `ScrollView` — it is NEVER snapshot-rendered via
//     `ImageRenderer` (scroll containers render BLANK there — the family-3
//     lesson; a wrapper snapshot would be a stable blank false-green, so
//     wrappers are covered by BEHAVIOR tests instead and MUST NOT get a
//     baseline).
//   • ZERO NEW PIXEL CONTENT: the body composes the existing snapshot-baselined
//     sub-surfaces (`CarouselHeaderView` / `CarouselRowView`) plus layout
//     modifiers — no new Text / Image / shape. ONE narrow, explicit exception
//     (rb-ios-scrollable-carousel-bgcolor): the root container paints
//     `.background(theme.background)`, mirroring `CarouselView` /
//     `VideoShopGridView`'s existing `widget_bgcolor` fill. This is NOT a new
//     design element — `theme` is the SAME derived value already piped into
//     the sub-surfaces below (their text / accent colors), just consumed a
//     second time as a fill. Visual correctness beyond that one fill stays
//     pinned by the sub-surfaces' own baselines; the fill itself cannot be
//     baselined (wrapper tier, see above) and is covered by a BEHAVIOR test
//     that samples the actual rendered pixel color instead.
//   • Interactions pass through UNTOUCHED as host-wired closures (nil → inert,
//     demo-constructible). `onSeeMore` goes STRAIGHT to the host (no
//     `videos.first` proxy — this is the host's real see-all entry point).
//     This layer NEVER calls core `simulate*` / template internals, never
//     paginates, never opens the player.
//   • MUST NOT be composed into `WidgetOverlayView` (snapshot-composed
//     container — its baseline would go blank).
//
// ESCAPE HATCH: a host needing a custom header placement / scroll behavior
// composes the sub-surfaces directly (the `rb-ios-widget-host-scroll` recipe):
// `CarouselHeaderView` fixed above its OWN `ScrollView(.horizontal) {
// CarouselRowView }`.
//
// iOS-14-safe SwiftUI only (`ScrollView(showsIndicators:)` is iOS-13+).

/// The drop-in scrolling carousel (wrapper tier): the `CarouselHeaderView`
/// FIXED above a wrapper-owned `ScrollView(.horizontal, showsIndicators: false)`
/// around a `CarouselRowView` rendering ALL `model.videos`, with the root
/// container painting `theme.background` (`widget_bgcolor`,
/// rb-ios-scrollable-carousel-bgcolor — the one narrow exception to the
/// zero-new-pixel-content rule, see the header comment). Host wires
/// `onSeeMore` / `onTapVideo`; nil closures render an inert demo form. Never
/// snapshot-baselined — behavior-tested.
public struct ScrollableCarouselView: View {
    /// Observed so a runtime language switch re-renders this view's localized copy
    /// (`rb-ios-i18n-string-table`; see `ReferenceUILanguage`).
    @ObservedObject var l10n = ReferenceUILanguage.shared

    /// The read-only widget content snapshot, passed through to the sub-surfaces.
    @ObservedObject public var model: WidgetModel

    /// The theme AS SUPPLIED by the caller (`ReferenceUIThemeResolver` output),
    /// before this surface overlays the `/sdk/widget` embed colors. Read `theme`,
    /// not this — the sub-surfaces receive the derived value.
    private let resolvedTheme: ReferenceUITheme

    /// The theme this surface actually paints with, passed through to the
    /// sub-surfaces. Derived per render from `resolvedTheme` + the model's
    /// `widgetColor` / `widgetBgcolor` (`widget-embed-colors`); EQUAL to
    /// `resolvedTheme` when nothing is configured.
    public var theme: ReferenceUITheme {
        ReferenceUIWidgetEmbedTheme.applyHostOverride(
            to: ReferenceUIWidgetEmbedTheme.derive(from: resolvedTheme,
                                                   widgetColor: model.widgetColor,
                                                   widgetBgcolor: model.widgetBgcolor),
            textHex: widgetTextColor,
            backgroundHex: widgetBackgroundColor)
    }

    /// Section title, forwarded to `CarouselHeaderView`. Defaults to「精選影片」.
    public let title: String

    /// Optional section subtitle, forwarded to `CarouselHeaderView`.
    public let subtitle: String?

    /// Host-facing header-row display switch (rb-ios-widget-carousel-header-
    /// visibility), forwarded UNTOUCHED to `CarouselHeaderView`. DEFAULT `true`
    /// (unchanged behavior) — `false` hides the WHOLE header row (title +
    /// subtitle + 「查看更多」), the card strip is unaffected.
    public let showsHeader: Bool

    /// Card width (pt), forwarded to `CarouselRowView`. Defaults to the design's 132.
    public let cardWidth: CGFloat

    /// Runtime media gate, forwarded to `CarouselRowView` (`true` → cards render
    /// `preview → cover → placeholder`).
    public let live: Bool

    /// Host's explicit widget text color (6-digit hex), applied AFTER the `/sdk/widget`
    /// derivation (`widget-embed-colors` host override). nil / unparseable → ignored.
    public let widgetTextColor: String?

    /// Host's explicit widget background color (6-digit hex); same semantics as
    /// `widgetTextColor`. No transparent option.
    public let widgetBackgroundColor: String?

    /// 「查看更多 ›」→ host-wired exit, passed through UNTOUCHED to
    /// `CarouselHeaderView` (the host's real see-all / list-navigation entry —
    /// no `videos.first` proxy here). nil → inert.
    private let onSeeMore: (() -> Void)?

    /// Card tap → host-wired exit, passed through UNTOUCHED to `CarouselRowView`
    /// (→ host → core open player for `item.id`). nil → inert.
    private let onTapVideo: ((LBVideoItem) -> Void)?

    public init(
        model: WidgetModel,
        theme: ReferenceUITheme,
        title: String = CarouselHeaderView.defaultTitle,
        subtitle: String? = nil,
        showsHeader: Bool = true,
        cardWidth: CGFloat = 132,
        live: Bool = false,
        widgetTextColor: String? = nil,
        widgetBackgroundColor: String? = nil,
        onSeeMore: (() -> Void)? = nil,
        onTapVideo: ((LBVideoItem) -> Void)? = nil
    ) {
        self.model = model
        self.resolvedTheme = theme
        self.title = title
        self.subtitle = subtitle
        self.showsHeader = showsHeader
        self.cardWidth = cardWidth
        self.live = live
        self.widgetTextColor = widgetTextColor
        self.widgetBackgroundColor = widgetBackgroundColor
        self.onSeeMore = onSeeMore
        self.onTapVideo = onTapVideo
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // FIXED header — outside the scroll container by construction.
            CarouselHeaderView(
                theme: theme,
                title: title,
                subtitle: subtitle,
                onSeeMore: onSeeMore,
                showsHeader: showsHeader)

            // Wrapper-owned horizontal scroll around the FULL strip
            // (`maxCards: nil` → ALL videos; intrinsic width via the row's
            // `.fixedSize(horizontal:)` is exactly what the ScrollView measures).
            ScrollView(.horizontal, showsIndicators: false) {
                CarouselRowView(
                    model: model,
                    theme: theme,
                    cardWidth: cardWidth,
                    live: live,
                    onTapVideo: onTapVideo)
                    // Bottom padding (rb-ios-carousel-bottom-padding): aligns the
                    // drop-in strip's bottom whitespace with design's `LBPCarousel`
                    // scroller (`padding: '0 16px 6px'`) and windowed `CarouselView`'s
                    // existing `cardRow` (`CarouselView.swift` — `cardWindow.padding
                    // (.bottom, 6)`). Added HERE (the caller/composition point), NOT
                    // inside `CarouselRowView` itself — that view is shared by BOTH
                    // this wrapper and the windowed `CarouselView.cardWindow`, which
                    // already applies its own `.padding(.bottom, 6)` at ITS call site;
                    // padding inside `CarouselRowView` would double up there to 12pt.
                    .padding(.bottom, 6)
            }
        }
        // `widget_bgcolor` fill (rb-ios-scrollable-carousel-bgcolor), mirroring
        // `CarouselView`'s modifier order (frame THEN background) so the fill
        // covers the full proposed width, not just the content's intrinsic
        // width — explicit rather than relying on the header's `Spacer` /
        // the horizontal `ScrollView` already being width-flexible. See the
        // header comment above for why this one fill is not a wrapper-tier
        // pixel-content violation.
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.background)
    }
}

#if DEBUG
struct ScrollableCarouselView_Previews: PreviewProvider {
    static var previews: some View {
        let theme = ReferenceUIThemePalette.minimal
        ScrollableCarouselView(
            model: CarouselView.demoModel(),
            theme: theme,
            subtitle: "本週最熱門的直播與影片")
            .frame(width: 393, height: 340)
            .background(theme.background)
            .previewDisplayName("scrollable carousel · drop-in")
            .previewLayout(.sizeThatFits)
    }
}
#endif
