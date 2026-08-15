import AppKit
import PDFKit

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 300
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    func image(for page: PDFPage, size: CGSize, revision: Int) -> NSImage {
        let key = "\(ObjectIdentifier(page).hashValue)-\(page.rotation)-\(revision)-\(Int(size.width))x\(Int(size.height))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image = page.thumbnail(of: size, for: .cropBox)
        let cost = Int(max(image.size.width * image.size.height * 4, 1))
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}
