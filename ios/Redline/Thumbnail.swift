import ImageIO
import PencilKit
import SwiftUI
import UIKit

@MainActor
enum ThumbnailStore {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    private static func key(_ item: Item, api: Api, pixels: Int, draft: Date?) -> NSString {
        "\(api.base)\(item.imageUrl)#\(pixels)#\(draft?.timeIntervalSinceReferenceDate ?? 0)" as NSString
    }

    static func cached(_ item: Item, api: Api, pixels: Int, draft: Date?) -> UIImage? {
        cache.object(forKey: key(item, api: api, pixels: pixels, draft: draft))
    }

    static func load(_ item: Item, api: Api, pixels: Int, draft: Date?) async -> UIImage? {
        let key = key(item, api: api, pixels: pixels, draft: draft)
        if let hit = cache.object(forKey: key) { return hit }
        let document = item.isDocument
        let aspect = max(0.0001, item.imageSize.w / max(1, item.imageSize.h))
        let wanted = document ? Double(pixels) * DocumentSheet.captureWidth / DocumentSheet.width : Double(pixels) * max(1, aspect / 1.6)
        let width = max(1, min(Int(item.imageSize.w), Int(wanted.rounded(.up))))
        let longSide = min(16384, max(width, Int((Double(width) / aspect).rounded(.up))))
        guard let data = try? await api.thumb(item, width: width) else { return nil }
        let ink = draft == nil ? nil : ReviewArchive.draftDrawing(item.id)
        let full = CGSize(width: item.imageSize.w, height: item.imageSize.h)
        let decoded = await Task.detached(priority: .utility) { render(data, maxPixels: longSide, full: full, ink: ink, document: document) }.value
        guard let decoded, !Task.isCancelled else { return decoded }
        #if DEBUG
        Perf.count("thumbnail decode")
        #endif
        cache.setObject(decoded, forKey: key, cost: decoded.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
        return decoded
    }

    nonisolated private static func render(_ data: Data, maxPixels: Int, full size: CGSize, ink: PKDrawing?, document: Bool) -> UIImage? {
        guard let full = compose(data, maxPixels: maxPixels, full: size, ink: ink) else { return nil }
        guard document, let cg = full.cgImage else { return full }
        let sheet = DocumentSheet.firstSheet(width: CGFloat(cg.width))
        let top = CGRect(x: sheet.minX, y: sheet.minY, width: sheet.width, height: sheet.width * 10 / 16).integral
        return cg.cropping(to: top).map { UIImage(cgImage: $0) } ?? full
    }

    nonisolated private static func compose(_ data: Data, maxPixels: Int, full: CGSize, ink: PKDrawing?) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let thumb = UIImage(cgImage: cg)
        guard let ink, !ink.strokes.isEmpty else { return thumb }
        let canvas = CanvasLayout.imageSize(pixels: full)
        let size = CGSize(width: cg.width, height: cg.height)
        let scale = size.width / max(1, canvas.width)
        let light = UITraitCollection(userInterfaceStyle: .light)
        var strokes: UIImage?
        light.performAsCurrent { strokes = ink.image(from: CGRect(origin: .zero, size: canvas), scale: scale) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            thumb.draw(in: CGRect(origin: .zero, size: size))
            strokes?.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

struct Thumbnail: View {
    let item: Item
    let api: Api
    var radius: CGFloat = Radius.thumb
    var draft: Date?
    @State private var image: UIImage?
    @State private var width: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    private var pixels: Int {
        let target = Int((width * displayScale).rounded(.up))
        return max(128, (target + 127) / 128 * 128)
    }

    private var key: String { "\(item.imageUrl)#\(width > 0 ? pixels : 0)#\(draft?.timeIntervalSinceReferenceDate ?? 0)" }

    var body: some View {
        Theme.paper
            .aspectRatio(16 / 10, contentMode: .fit)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                } else {
                    SkeletonBlock(radius: 0, fill: Theme.surfaceSunken)
                        .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle.smooth(radius))
            .accessibilityHidden(true)
            .task(id: key) {
                guard width > 0 else { return }
                if let hit = ThumbnailStore.cached(item, api: api, pixels: pixels, draft: draft) { image = hit; return }
                if let loaded = await ThumbnailStore.load(item, api: api, pixels: pixels, draft: draft) {
                    if image == nil { withAnimation(.easeOut(duration: 0.2)) { image = loaded } } else { image = loaded }
                    #if DEBUG
                    Trace.sinceLaunch("first thumb")
                    #endif
                }
            }
    }
}
