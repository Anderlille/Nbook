import SwiftUI
import UIKit

/// Recognizes a page swipe alongside the list or scroll view's own pan gesture.
struct PageSwipe: UIGestureRecognizerRepresentable {
    enum Direction {
        case left, right

        func distance(_ offset: CGPoint) -> CGFloat {
            self == .left ? -offset.x : offset.x
        }
    }

    static let minimumDistance: CGFloat = 100

    let direction: Direction
    var isEnabled = true
    /// How far the finger must travel before this swipe counts; callers that want an easier
    /// gesture than the default can lower it.
    var threshold: CGFloat = PageSwipe.minimumDistance
    /// Touches that start this close to the leading edge are left to the system's own back
    /// gesture, so the two never pop the same screen twice.
    var leadingEdgeGuard: CGFloat = 0
    /// The fraction of the view's width, measured from the leading edge, where this swipe may
    /// start. `1` allows the whole page; smaller values keep it within thumb reach of the left
    /// without claiming the middle of the screen.
    var leadingBandFraction: CGFloat = 1
    var onMove: ((CGFloat) -> Void)? = nil
    let onEnd: (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(direction: direction, leadingEdgeGuard: leadingEdgeGuard,
                    leadingBandFraction: leadingBandFraction)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        recognizer.maximumNumberOfTouches = 1
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.direction = direction
        context.coordinator.leadingEdgeGuard = leadingEdgeGuard
        context.coordinator.leadingBandFraction = leadingBandFraction
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view)
        let distance = direction.distance(translation)
        switch recognizer.state {
        case .began:
            // Belt and braces: remember where the finger landed so a move that slipped past the
            // delegate check can still be ignored.
            context.coordinator.recordStart(recognizer)
        case .changed:
            guard context.coordinator.startsInsideBand(recognizer) else { return }
            onMove?(distance)
        case .ended:
            guard context.coordinator.startsInsideBand(recognizer) else { onEnd(false); return }
            onEnd(distance >= threshold && distance > abs(translation.y))
        case .cancelled:
            onEnd(false)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var direction: Direction
        var leadingEdgeGuard: CGFloat
        var leadingBandFraction: CGFloat
        private var startX: CGFloat?

        init(direction: Direction, leadingEdgeGuard: CGFloat = 0, leadingBandFraction: CGFloat = 1) {
            self.direction = direction
            self.leadingEdgeGuard = leadingEdgeGuard
            self.leadingBandFraction = leadingBandFraction
        }

        /// The band never grows past a thumb's reach, whatever the screen width.
        private func bandLimit(_ view: UIView?) -> CGFloat {
            guard let view, view.bounds.width > 0 else { return 32 }
            return min(view.bounds.width * leadingBandFraction, 32)
        }

        func recordStart(_ recognizer: UIPanGestureRecognizer) {
            startX = recognizer.location(in: recognizer.view).x
        }

        func startsInsideBand(_ recognizer: UIPanGestureRecognizer) -> Bool {
            guard leadingBandFraction < 1 else { return true }
            let limit = bandLimit(recognizer.view)
            let x = startX ?? recognizer.location(in: recognizer.view).x
            return x <= limit
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return direction.distance(velocity) > abs(velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let view = gestureRecognizer.view, view.bounds.width > 0 {
                let x = touch.location(in: view).x
                // The system's back gesture owns the leading edge; a second recognizer there
                // would pop the stack twice.
                if leadingEdgeGuard > 0, x < leadingEdgeGuard { return false }
                // Keep the gesture near the left without claiming the whole page.
                if leadingBandFraction < 1, x > bandLimit(view) { return false }
            }
            // Leave horizontal Markdown scrolling and text editing to the control under the finger.
            var current = touch.view
            while let view = current, view !== gestureRecognizer.view {
                if view is UITextField { return false }
                if let text = view as? UITextView, text.selectedRange.length > 0 { return false }
                if let scroll = view as? UIScrollView, scroll.isScrollEnabled {
                    let insets = scroll.adjustedContentInset
                    if scroll.contentSize.width + insets.left + insets.right > scroll.bounds.width + 1 {
                        return false
                    }
                }
                current = view.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIPanGestureRecognizer
        }
    }
}
