import ImageIO
import PencilKit
import UIKit

enum Composer {
    static func decode(_ data: Data, maxDimension: Int = .max) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxDimension, max(width, height)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    static func normalized(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: pixels, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: pixels))
        }
    }

    static func body(image: UIImage, drawing: PKDrawing, speech: [SpeechSegment]? = nil, plan: SendPlan? = nil) throws -> ReviewBody {
        let pixels = image.size
        let k = CanvasLayout.scale(forPixelWidth: pixels.width)
        let content = CanvasLayout.imageSize(pixels: pixels)
        let rect = CGRect(origin: .zero, size: content)

        let format = UIGraphicsImageRendererFormat()
        format.scale = k
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: content, format: format).image { ctx in
            Theme.paperUI.setFill()
            ctx.fill(rect)
            image.draw(in: rect)
            var ink = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                ink = drawing.image(from: rect, scale: k)
            }
            ink.draw(in: rect)
        }
        guard let png = rendered.pngData() else { throw ApiError(message: "Could not encode the image.") }

        let planned = plan.flatMap { $0.strokeIDs.count == drawing.strokes.count ? $0 : nil }
        let ids = planned?.strokeIDs
        let strokes = drawing.strokes.enumerated().map { index, stroke -> Stroke in
            let widths = stroke.path.map { Double($0.size.width) }
            let average = widths.isEmpty ? 0 : widths.reduce(0, +) / Double(widths.count)
            let b = stroke.renderBounds
            return Stroke(
                id: (ids?[index] ?? UUID()).uuidString,
                tool: stroke.ink.inkType.rawValue,
                color: hex(stroke.ink.color),
                width: average * Double(k),
                bbox: Rect(x: b.minX * k, y: b.minY * k, w: b.width * k, h: b.height * k),
                createdAt: IsoDate.string(stroke.path.creationDate)
            )
        }
        return ReviewBody(
            annotatedPng: png.base64EncodedString(),
            imageSize: Size(w: pixels.width, h: pixels.height),
            canvasSize: Size(w: content.width * k, h: content.height * k),
            strokes: strokes,
            speech: speech?.isEmpty == false ? speech : nil,
            steps: planned.flatMap { $0.steps.isEmpty ? nil : $0.steps }
        )
    }

    private static func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
