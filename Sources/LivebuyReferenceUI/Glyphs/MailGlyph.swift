import SwiftUI

// MARK: - MailGlyph — hand-drawn "信箱" glyph (design `Icons.mail`, 24px viewBox)
//
// Spec: `reference-ui-rendering/spec.md` (rb-ios-comment-moderation)
// Design: `design/shared/icons.jsx` `Icons.mail` (stroke 1.9, round caps / joins):
//
//   <rect x="3" y="5" width="18" height="14" rx="2" /><path d="M3.5 6.5L12 12L20.5 6.5" />
//
// The rounded rectangle is a `Path.addRoundedRect` (no SVG arc command). Used by the moderation
// block-list contact hint (16pt).
//
// Pure presentation: only `size` / `color`. iOS-14-safe.

/// The design's envelope glyph, hand-drawn to match `Icons.mail`.
public struct MailGlyph: View {

    /// The glyph box side length (pt). Proportions scale by `size / 24`.
    public let size: CGFloat

    /// The stroke color.
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Self.mailPath(size: size)
            .stroke(color, style: StrokeStyle(lineWidth: Self.strokeWidth * size / 24.0,
                                              lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }

    /// `Icons.mail` stroke width (`stroke="1.9"`).
    static let strokeWidth: CGFloat = 1.9

    /// Envelope body + flap `Path` at a given box size — pure, unit-testable.
    static func mailPath(size: CGFloat) -> Path {
        let s = size / 24.0
        return Path { p in
            p.addRoundedRect(in: CGRect(x: 3 * s, y: 5 * s, width: 18 * s, height: 14 * s),
                             cornerSize: CGSize(width: 2 * s, height: 2 * s))
            p.move(to: CGPoint(x: 3.5 * s, y: 6.5 * s))
            p.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
            p.addLine(to: CGPoint(x: 20.5 * s, y: 6.5 * s))
        }
    }
}
