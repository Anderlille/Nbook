import NodeSeekCore
import SwiftUI

struct CommentSignatureView: View {
    let html: String
    let floor: Int
    @Environment(\.forumDocumentURL) private var documentURL

    var body: some View {
        let signature = styledSignature
        let images = ForumSignature.images(html, baseURL: documentURL)
        if !signature.characters.isEmpty || !images.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Rectangle().fill(Color.seekHairline).frame(height: 0.5)
                    .accessibilityHidden(true)
                if !signature.characters.isEmpty {
                    TextWithTrailingLabel(text: Text(signature).font(.subheadline), label: nil,
                                          hasLinks: signature.runs.contains { $0.link != nil })
                        .accessibilityIdentifier("comment-signature-\(floor)")
                }
                // Signatures often carry a banner from an image host; the text pass cannot hold it.
                ForEach(images, id: \.self) { url in
                    ForumImageView(url: url, alt: "")
                        .frame(maxHeight: 180)
                }
            }
        }
    }

    private var styledSignature: AttributedString {
        var signature = ForumSignature.attributed(html, baseURL: documentURL)
        let linkRanges = signature.runs.filter { $0.link != nil }.map(\.range)
        signature.foregroundColor = Color.secondary
        for range in linkRanges {
            signature[range].foregroundColor = Color.seekGreen
        }
        return signature
    }
}
