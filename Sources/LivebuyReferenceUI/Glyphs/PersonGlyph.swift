import SwiftUI

// MARK: - PersonGlyph — hand-drawn filled "人" glyph (design `Icons.person`, 24px viewBox)
//
// Spec: `reference-ui-rendering/spec.md` (rb-ios-comment-moderation)
// Design: `design/shared/icons.jsx` `Icons.person` (filled, `stroke="none"`):
//
//   <circle cx="12" cy="8" r="3.4" />
//   <path d="M5.2 19C5.2 14.4 8.4 12.8 12 12.8C15.6 12.8 18.8 14.4 18.8 19Z" />
//
// Cubic béziers only (no arc). Used by the moderation chat-action "封鎖名單與聯絡我們" row (18pt).
//
// Pure presentation: only `size` / `color`. iOS-14-safe.

/// The design's filled person glyph (head + shoulders), hand-drawn to match `Icons.person`.
public struct PersonGlyph: View {

    /// The glyph box side length (pt). Proportions scale by `size / 24`.
    public let size: CGFloat

    /// The fill color.
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Self.personPath(size: size)
            .fill(color)
            .frame(width: size, height: size)
    }

    /// Head circle + shoulders `Path` at a given box size — pure, unit-testable.
    static func personPath(size: CGFloat) -> Path {
        let s = size / 24.0
        let pt: (CGFloat, CGFloat) -> CGPoint = { x, y in CGPoint(x: x * s, y: y * s) }
        return Path { p in
            p.addEllipse(in: CGRect(x: (12 - 3.4) * s, y: (8 - 3.4) * s, width: 6.8 * s, height: 6.8 * s))
            p.move(to: pt(5.2, 19))
            p.addCurve(to: pt(12, 12.8), control1: pt(5.2, 14.4), control2: pt(8.4, 12.8))
            p.addCurve(to: pt(18.8, 19), control1: pt(15.6, 12.8), control2: pt(18.8, 14.4))
            p.closeSubpath()
        }
    }
}
