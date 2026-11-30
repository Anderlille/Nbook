import SwiftUI

/// The same left-edge back swipe the thread page uses, for the rest of the pushed screens.
private struct SwipeBackModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var drag: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: drag)
            .scaleEffect(1 - min(drag / 1400, 0.06), anchor: .center)
            .gesture(PageSwipe(direction: .right,
                               threshold: 48,
                               leadingEdgeGuard: 24,
                               leadingBandFraction: 0.15,
                               onMove: { distance in drag = max(0, distance) }) { completed in
                if completed {
                    drag = 0
                    dismiss()
                } else {
                    withAnimation(.snappy(duration: 0.2)) { drag = 0 }
                }
            })
    }
}

extension View {
    /// Adds the thread page's back swipe to any pushed screen.
    func swipeBack() -> some View { modifier(SwipeBackModifier()) }
}
