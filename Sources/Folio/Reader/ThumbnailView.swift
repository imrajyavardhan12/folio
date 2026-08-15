import AppKit
import PDFKit
import SwiftUI

struct PageThumbnailView: NSViewRepresentable {
    let page: PDFPage
    let size: CGSize
    let revision: Int

    func makeNSView(context: Context) -> NSImageView {
        let imageView = NSImageView(frame: .zero)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 2
        imageView.layer?.borderWidth = 0.5
        imageView.layer?.borderColor = NSColor.separatorColor.cgColor
        imageView.image = ThumbnailCache.shared.image(for: page, size: size, revision: revision)
        return imageView
    }

    func updateNSView(_ imageView: NSImageView, context: Context) {
        imageView.image = ThumbnailCache.shared.image(for: page, size: size, revision: revision)
    }
}
