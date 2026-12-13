import CoreGraphics

enum CanvasFit {
    static func scale(bounds: CGSize, top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat, content: CGSize, document: Bool) -> CGFloat? {
        let area = CGSize(width: bounds.width - left - right, height: bounds.height - top - bottom)
        guard area.width > 0, area.height > 0, content.width > 0, content.height > 0 else { return nil }
        return document ? area.width / content.width : min(area.width / content.width, area.height / content.height)
    }
}
