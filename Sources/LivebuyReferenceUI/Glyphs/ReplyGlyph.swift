import SwiftUI

// MARK: - ReplyGlyph — hand-drawn filled reply arrow (design `Icons.reply`, viewBox 0 0 512 512)
//
// Spec: `reference-ui-rendering/spec.md` (rb-ios-chat-ai-tag-reply-line)
// Design: `design/shared/icons.jsx` `Icons.reply` (Font Awesome 5 solid `fa-reply`, filled, no
// stroke) — the chat quote line's leading icon (`moments.jsx:LBChatLine`, `size 9`, `#A0A0A0`;
// `design/contract/claude-design-sync.md` D11). Lines + cubic béziers only, no arc
// (`icon-authoring.md` rule 1). Relative `c` / `v` / `V` / `l` segments are transcribed to
// absolute coordinates:
//   M8.309 189.836 L184.313 37.851
//   C199.719 24.546 224 35.347 224 56.015          L224 136.068           (v80.053)
//   C384.629 137.907 512 170.1 512 322.326                                 (c160.629 1.839 …)
//   C512 383.767 472.419 444.635 428.667 476.458                           (c0 61.441 …)
//   C415.014 486.389 395.556 473.925 400.59 457.827                        (c-13.653 9.931 …)
//   C445.934 312.815 379.083 274.317 224 272.085                           (c45.344 -145.012 …)
//   L224 360                                                               (V360)
//   C224 380.7 199.7 391.453 184.313 378.164                               (c0 20.7 …)
//   L8.309 226.164                                                         (l-176.004 -152)
//   C-2.762 216.602 -2.777 199.411 8.309 189.836 Z                         (c-11.071 -9.562 …)
//
// Square viewBox → uniform `size / 512` scale. Pure presentation: only `size` / `color`.
// iOS-14-safe (`Path` / `.fill` / `.frame`).

/// The design's filled reply-arrow glyph, hand-drawn to match `Icons.reply`.
public struct ReplyGlyph: View {

    /// The glyph box side length (pt). Proportions scale by `size / 512`.
    public let size: CGFloat

    /// The fill color.
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Self.replyPath(size: size)
            .fill(color)
            .frame(width: size, height: size)
    }

    /// Builds the reply-arrow `Path` at a given box size — pure, unit-testable.
    static func replyPath(size: CGFloat) -> Path {
        let s = size / 512.0
        let pt: (CGFloat, CGFloat) -> CGPoint = { x, y in CGPoint(x: x * s, y: y * s) }
        return Path { p in
            p.move(to: pt(8.309, 189.836))
            p.addLine(to: pt(184.313, 37.851))
            p.addCurve(to: pt(224, 56.015), control1: pt(199.719, 24.546), control2: pt(224, 35.347))
            p.addLine(to: pt(224, 136.068))
            p.addCurve(to: pt(512, 322.326), control1: pt(384.629, 137.907), control2: pt(512, 170.1))
            p.addCurve(to: pt(428.667, 476.458), control1: pt(512, 383.767), control2: pt(472.419, 444.635))
            p.addCurve(to: pt(400.59, 457.827), control1: pt(415.014, 486.389), control2: pt(395.556, 473.925))
            p.addCurve(to: pt(224, 272.085), control1: pt(445.934, 312.815), control2: pt(379.083, 274.317))
            p.addLine(to: pt(224, 360))
            p.addCurve(to: pt(184.313, 378.164), control1: pt(224, 380.7), control2: pt(199.7, 391.453))
            p.addLine(to: pt(8.309, 226.164))
            p.addCurve(to: pt(8.309, 189.836), control1: pt(-2.762, 216.602), control2: pt(-2.777, 199.411))
            p.closeSubpath()
        }
    }
}
