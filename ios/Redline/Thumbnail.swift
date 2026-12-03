import ImageIO
import SwiftUI
import UIKit

@MainActor
enum ThumbnailStore {
    private static let cache = NSCache<NSString, UIImage>()

    static func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    static func load(_ item: Item, api: Api) async -> UIImage? {
        let key = "\(api.base)\(item.imageUrl)"
        if let hit = cached(key) { return hit }
        guard let data = try? await api.image(item) else { return nil }
        let decoded = await Task.detached(priority: .utility) { downsample(data, maxPixels: 640) }.value
        guard let decoded else { return nil }
        cache.setObject(decoded, forKey: key as NSString)
        return decoded
    }

    nonisolated private static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct Thumbnail: View {
    let item: Item
    let api: Api
    var radius: CGFloat = Radius.thumb
    @State private var image: UIImage?

    var body: some View {
        Theme.paper
            .aspectRatio(16 / 10, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    SkeletonBlock(radius: 0, fill: Theme.separator)
                }
            }
            .clipShape(RoundedRectangle.smooth(radius))
            .accessibilityHidden(true)
            .task(id: item.imageUrl) {
                image = await ThumbnailStore.load(item, api: api)
            }
    }
}
