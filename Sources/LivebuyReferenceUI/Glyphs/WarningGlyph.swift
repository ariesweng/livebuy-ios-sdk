import SwiftUI

// MARK: - WarningGlyph — hand-drawn "檢舉" warning triangle (design `Icons.warning`, 24px viewBox)
//
// Spec: `reference-ui-rendering/spec.md` (rb-ios-comment-moderation)
// Design: `design/shared/icons.jsx` `Icons.warning` (stroke 2, round caps / joins):
//
//   <path d="M12 3.5L21.5 20.5L2.5 20.5Z" /><path d="M12 9.5v5" />
//   <circle cx="12" cy="17.5" r="1.1" fill=currentColor stroke="none" />
//
// Lines only (no arc). The dot is a FILLED circle drawn as a separate shape so it is not
// stroked. The moderation chat-action report row draws it at 18pt.
//
// Pure presentation: only `size` / `color`. iOS-14-safe.

/// The design's warning-triangle glyph, hand-drawn to match `Icons.warning`.
public struct WarningGlyph: View {

    /// The glyph box side length (pt). Proportions scale by `size / 24`.
    public let size: CGFloat

    /// The stroke / dot color.
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        ZStack {
            Self.outlinePath(size: size)
                .stroke(color, style: StrokeStyle(lineWidth: Self.strokeWidth * size / 24.0,
                                                  lineCap: .round, lineJoin: .round))
            Self.dotPath(size: size).fill(color)
        }
        .frame(width: size, height: size)
    }

    /// `Icons.warning` stroke width (`stroke="2"`).
    static let strokeWidth: CGFloat = 2

    /// Triangle + exclamation stem (stroked) — pure.
    static func outlinePath(size: CGFloat) -> Path {
        let s = size / 24.0
        return Path { p in
            p.move(to: CGPoint(x: 12 * s, y: 3.5 * s))
            p.addLine(to: CGPoint(x: 21.5 * s, y: 20.5 * s))
            p.addLine(to: CGPoint(x: 2.5 * s, y: 20.5 * s))
            p.closeSubpath()
            p.move(to: CGPoint(x: 12 * s, y: 9.5 * s))
            p.addLine(to: CGPoint(x: 12 * s, y: 14.5 * s))
        }
    }

    /// Exclamation dot (filled, r = 1.1 at (12, 17.5)) — pure.
    static func dotPath(size: CGFloat) -> Path {
        let s = size / 24.0
        return Path { p in
            p.addEllipse(in: CGRect(x: (12 - 1.1) * s, y: (17.5 - 1.1) * s,
                                    width: 2.2 * s, height: 2.2 * s))
        }
    }
}
