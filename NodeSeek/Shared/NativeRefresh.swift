import SwiftUI
import UIKit

/// Pull-to-refresh driven by UIKit's own `UIRefreshControl` instead of SwiftUI's `.refreshable`.
///
/// Both use the same control, but SwiftUI sets the scroll view's content inset without animation,
/// so the list jumps a frame the moment the pull passes its threshold — visible as a flash on the
/// pinned bar. Attaching the control ourselves lets UIKit animate that transition as it does in
/// every native app.
private struct NativeRefreshModifier: ViewModifier {
    let action: () async -> Void

    @State private var coordinator = NativeRefreshCoordinator()

    func body(content: Content) -> some View {
        content.background {
            ScrollViewProbe { scrollView in
                coordinator.action = action
                coordinator.attach(to: scrollView)
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Native pull-to-refresh that opens smoothly, without the system control's one-frame jump.
    func nativeRefresh(action: @escaping () async -> Void) -> some View {
        modifier(NativeRefreshModifier(action: action))
    }
}

@MainActor
private final class NativeRefreshCoordinator: NSObject {
    var action: (() async -> Void)?
    private weak var scrollView: UIScrollView?
    private weak var control: UIRefreshControl?

    func attach(to scrollView: UIScrollView) {
        self.scrollView = scrollView
        // SwiftUI rebuilds the list on updates and may clear the control; put it back.
        if let control, scrollView.refreshControl === control { return }

        let control = UIRefreshControl()
        control.addTarget(self, action: #selector(triggered), for: .valueChanged)
        scrollView.refreshControl = control
        self.control = control
    }

    @objc private func triggered() {
        Task { @MainActor in
            await action?()
            control?.endRefreshing()
        }
    }
}

private struct ScrollViewProbe: UIViewRepresentable {
    let onScrollView: (UIScrollView) -> Void

    func makeUIView(context: Context) -> ProbeView { ProbeView(onScrollView: onScrollView) }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onScrollView = onScrollView
        uiView.locate()
    }

    final class ProbeView: UIView {
        var onScrollView: (UIScrollView) -> Void

        init(onScrollView: @escaping (UIScrollView) -> Void) {
            self.onScrollView = onScrollView
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            locate()
        }

        func locate() {
            guard window != nil else { return }
            var parent = superview
            while let view = parent {
                if let scroll = Self.list(in: view) {
                    onScrollView(scroll)
                    return
                }
                parent = view.superview
            }
        }

        /// The scroll view holding the list, picked by content height so a nested horizontal
        /// carousel is never mistaken for it.
        private static func list(in view: UIView) -> UIScrollView? {
            var best: UIScrollView?
            var bestHeight: CGFloat = 0
            func walk(_ node: UIView) {
                for sub in node.subviews {
                    if let scroll = sub as? UIScrollView, scroll.bounds.width > 0 {
                        let height = scroll.contentSize.height
                        if height > bestHeight {
                            bestHeight = height
                            best = scroll
                        }
                    }
                    walk(sub)
                }
            }
            walk(view)
            return best
        }
    }
}
