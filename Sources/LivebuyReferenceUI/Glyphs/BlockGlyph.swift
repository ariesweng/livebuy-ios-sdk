import SwiftUI

// MARK: - BlockGlyph — hand-drawn "封鎖" glyph (design `Icons.block`, 24px viewBox)
//
// Spec: `reference-ui-rendering/spec.md` (rb-ios-comment-moderation)
// Design: `design/shared/icons.jsx` `Icons.block` (stroke family, stroke 1.8, round caps / joins,
// no `arc` path — `design/contract/claude-design-sync.md` D12):
//
//   <circle cx="12" cy="12" r="8.5" /><path d="M6 6l12 12" />
//
// The circle is drawn as an ellipse in a `Path` (no SVG elliptical-arc command, so
// `icon-authoring.md` rule 1 needs no conversion). Rule 2 (smallest real render size): the
// moderation chat-action row draws it at 18pt, so the snapshot `moderation-block-glyph-18pt`
// previews it at that actual size (the helper renders at a fixed 2x).
//
// Pure presentation: only `size` / `color`. iOS-14-safe (`Path` / `.stroke` / `.frame`).

/// The design's "封鎖" glyph (circle with a diagonal slash), hand-drawn to match `Icons.block`.
public struct BlockGlyph: View {

    /// The glyph box side length (pt). Proportions scale by `size / 24`.
    public let size: CGFloat

    /// The stroke color.
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Self.blockPath(size: size)
            .stroke(color, style: StrokeStyle(lineWidth: Self.strokeWidth * size / 24.0,
                                              lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }

    /// `Icons.block` stroke width (`Icon`'s default `stroke = 1.8`, 24px viewBox).
    static let strokeWidth: CGFloat = 1.8

    /// Builds the circle + slash `Path` at a given box size — pure, unit-testable.
    static func blockPath(size: CGFloat) -> Path {
        let s = size / 24.0
        return Path { p in
            p.addEllipse(in: CGRect(x: (12 - 8.5) * s, y: (12 - 8.5) * s,
                                    width: 17 * s, height: 17 * s))
            p.move(to: CGPoint(x: 6 * s, y: 6 * s))
            p.addLine(to: CGPoint(x: 18 * s, y: 18 * s))
        }
    }
}
