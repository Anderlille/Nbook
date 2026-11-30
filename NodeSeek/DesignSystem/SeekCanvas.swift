import SwiftUI

extension EnvironmentValues {
    /// Kept for the split layout, which used to suppress the canvas glow on its right pane.
    @Entry var suppressesCanvasGlow = false
}

struct SeekCanvas: View {
    var body: some View {
        Color.seekCanvas
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
