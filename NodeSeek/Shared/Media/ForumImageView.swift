import NodeSeekClient
import NodeSeekCore
import SwiftUI

struct ForumImageView: View {
    let url: URL
    let alt: String
    var size: ForumImageLoader.Size = .full
    var onOpenImages: ((ImageGallery) -> Void)?
    @Environment(\.defersForumImagesUntilVisible) private var defersLoading
    @Namespace private var source
    @State private var gallery: ImageGallery?

    var body: some View {
        let item = ImageGallery.Item(url: url, alt: alt)
        ForumImageContent(url: url, size: size, defersLoading: defersLoading, prioritized: defersLoading || size == .thumbnail) { image in
            Button {
                let opened = ImageGallery(items: [item], startIndex: 0, initialImage: image, source: source)
                if let onOpenImages { onOpenImages(opened) }
                else { gallery = opened }
            } label: {
                ForumImageBody(image: image, label: item.label)
                    .clipShape(.rect(cornerRadius: 12))
            }
            .matchedTransitionSource(id: source, in: source) { $0.clipShape(.rect(cornerRadius: 12)) }
            .buttonStyle(.plain)
            .accessibilityHint("打开全屏图片")
        }
        .id(url)
        .fullScreenCover(item: $gallery) { ImageViewer(gallery: $0, initialImageIsThumbnail: size == .thumbnail) }
    }
}

struct ForumImageContent<Content: View>: View {
    let url: URL
    var size: ForumImageLoader.Size = .full
    var initialImage: CGImage?
    var previewImage: CGImage?
    var defersLoading = false
    var prioritized = false
    @ViewBuilder var content: (CGImage) -> Content
    @State private var hasBeenVisible = false
    @State private var image: CGImage?
    @State private var failed = false
    @State private var attempt = 0

    private var canLoad: Bool { !defersLoading || hasBeenVisible }

    var body: some View {
        Group {
            if let image = initialImage ?? image ?? previewImage {
                content(image)
                    .overlay(alignment: .bottom) {
                        if failed {
                            Button("重试") { attempt += 1 }
                                .buttonStyle(.glass)
                                .padding(.bottom, 12)
                        }
                    }
            } else if failed {
                VStack(spacing: 12) {
                    Label("图片暂时无法加载", image: .inkBrokenPhoto).foregroundStyle(.secondary)
                    Button("重试") { attempt += 1 }
                }.frame(maxWidth: .infinity).padding(24).background(Color.seekSurface, in: .rect(cornerRadius: 12))
            } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
        }
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            if defersLoading, visible { hasBeenVisible = true }
        }
        .task(id: canLoad ? attempt : nil) {
            guard canLoad, initialImage == nil, image == nil else { return }
            failed = false
            do {
                if url.pathExtension.lowercased() == "svg"
                    || url.absoluteString.lowercased().contains(".svg") {
                    // ImageIO cannot decode SVG; WebKit draws it and hands back a bitmap.
                    let width = size == .thumbnail ? 320 : 720
                    if let rendered = await SVGImageRenderer.shared.image(for: url, width: CGFloat(width)) {
                        try Task.checkCancellation()
                        image = rendered
                        return
                    }
                    failed = true
                    return
                }
                let result = try await ForumImageLoader.shared.load(url, size: size, prioritized: prioritized)
                try Task.checkCancellation()
                image = result
            } catch ImageFormatError.vector {
                // ImageIO cannot decode it; WebKit draws it and hands back a bitmap.
                let width = size == .thumbnail ? 320 : 720
                if let rendered = await SVGImageRenderer.shared.image(for: url, width: CGFloat(width)) {
                    try? Task.checkCancellation()
                    image = rendered
                } else if !Task.isCancelled {
                    failed = true
                }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

/// Drawn the way the site draws it: the column's width, with the height following the picture.
private struct ForumImageBody: View {
    let image: CGImage
    let label: String

    /// Wide enough for the reading column on iPad, never wider than the phone screen.
    static var ceiling: CGFloat {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen.bounds.width ?? SeekLayout.columnWidth
        return min(SeekLayout.columnWidth, screen - 2 * SeekLayout.gutter)
    }

    var body: some View {
        Image(image, scale: 1, label: Text(verbatim: label))
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            // A container that proposes an unbounded width (a horizontal scroller, for one)
            // would otherwise draw the picture at its natural size. The ceiling is the narrower
            // of the reading column and the screen, so a wide picture can never leave the bubble.
            .frame(maxWidth: Self.ceiling)
    }
}

extension EnvironmentValues {
    @Entry var defersForumImagesUntilVisible = false
}
