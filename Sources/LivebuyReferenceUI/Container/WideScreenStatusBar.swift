import SwiftUI

// MARK: - Full-screen player on wide screens hides the system status bar
//
// rb-ios-player-wide-screen-hide-status-bar. On iPhone Duo the status bar is a side column that
// takes 84 pt off the player. Hiding it lets the player use the whole screen (inner display: the
// right inset drops to 0; outer display: the indicators disappear, the inset stays).
// Ordinary phones in portrait are deliberately left unchanged.

/// Short side ÷ long side above which a screen counts as wide. iPhone Duo outer 0.69, inner 0.70,
/// iPad ≥ 0.69; portrait phones 0.46 – 0.56.
let lbWideScreenAspectThreshold: CGFloat = 0.6

/// `fullSize` MUST include the safe area, so the answer does not change when the bar hides.
func lbIsWideScreen(_ fullSize: CGSize) -> Bool {
    let long = max(fullSize.width, fullSize.height)
    guard long > 0 else { return false }
    return min(fullSize.width, fullSize.height) / long > lbWideScreenAspectThreshold
}

/// `additionalSafeAreaInsets` that makes the child's left / right insets equal the container's.
/// Top and bottom are left alone. `applied` is the correction already in effect.
func lbSideInsetCorrection(container: UIEdgeInsets,
                           child: UIEdgeInsets,
                           applied: UIEdgeInsets) -> UIEdgeInsets {
    var result = applied
    result.left = container.left - (child.left - applied.left)
    result.right = container.right - (child.right - applied.right)
    return result
}

/// Width of the trailing column the drop-in player gave to its controls although a camera sits at
/// its top (iPhone Duo outer display: 84 pt). Top-right buttons drop below the camera while it is
/// non-zero; everything else uses the full width. 0 everywhere else.
final class LBCameraColumn: ObservableObject {
    static let shared = LBCameraColumn()
    /// How far a top-right button moves down. The camera's reserved region on the Duo outer display
    /// is 84×82 pt from the screen corner; the buttons sit 10 pt or more below the top already.
    static let drop: CGFloat = 76
    @Published private(set) var width: CGFloat = 0
    private var owner: ObjectIdentifier?

    /// Called from layout, so the publish is deferred out of the current view update.
    func update(_ newWidth: CGFloat, by source: AnyObject) {
        let id = ObjectIdentifier(source)
        owner = id
        publish(newWidth)
    }

    /// A newer player may already own the value; then leave it alone.
    func release(_ source: ObjectIdentifier) {
        guard owner == source else { return }
        owner = nil
        publish(0)
    }

    private func publish(_ newWidth: CGFloat) {
        DispatchQueue.main.async { if self.width != newWidth { self.width = newWidth } }
    }
}

/// Moves a top-right control below the corner camera.
struct LBBelowCornerCamera: ViewModifier {
    @ObservedObject private var camera = LBCameraColumn.shared

    func body(content: Content) -> some View {
        content.offset(y: camera.width > 0 ? LBCameraColumn.drop : 0)
    }
}

struct LBWideScreenStatusBarHidden: ViewModifier {
    /// `false` while the player is minimized / closed, so the host gets its status bar back.
    let active: Bool
    @State private var fullSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { fullSize = proxy.size }
                        .onChange(of: proxy.size) { fullSize = $0 }
                }
                .edgesIgnoringSafeArea(.all))
            .statusBar(hidden: active && lbIsWideScreen(fullSize))
    }
}
