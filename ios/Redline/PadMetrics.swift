import UIKit
import SwiftUI

struct PadMetrics: Equatable {
    let size: CGSize
    let safe: EdgeInsets
    var inspectorWidth: CGFloat = 0
    var panelHeight: CGFloat = 0
    var slimDock = false

    static func waves(size: CGSize, safe: EdgeInsets, collapsed: Bool = false) -> PadMetrics {
        var m = PadMetrics(size: size, safe: safe)
        if !collapsed && m.landscape && size.width >= 870 && size.height >= 620 {
            m.inspectorWidth = min(400, max(320, (size.width * 0.332).rounded())) + safe.trailing
        } else if m.landscape && size.width >= 650 {
            m.slimDock = true
            m.panelHeight = 80 + safe.bottom
        } else {
            m.panelHeight = (m.phone ? 300 : 286) + safe.bottom
        }
        return m
    }

    var landscape: Bool { size.width > size.height }
    var phone: Bool { size.width < 500 }
    var sideInspector: Bool { inspectorWidth > 0 }
    var bottomPanel: Bool { panelHeight > 0 }
    var dockBottom: CGFloat { bottomPanel ? panelHeight : safe.bottom }
    var contentLeft: CGFloat { (phone ? 12 : 20) + safe.leading }
    var clipRight: CGFloat { inspectorWidth }
    var contentRight: CGFloat {
        if sideInspector { return clipRight + 20 }
        return 16 + safe.trailing
    }
    var pageInset: UIEdgeInsets {
        UIEdgeInsets(
            top: (landscape ? 80 : 72) + safe.top,
            left: contentLeft,
            bottom: bottomPanel ? panelHeight + 12 : 24 + safe.bottom,
            right: contentRight
        )
    }
    var clipLeft: CGFloat { safe.leading }
    var clipTop: CGFloat { pageInset.top - 6 }
    var clipBottom: CGFloat { bottomPanel ? panelHeight : 12 + safe.bottom }
    var chromeRight: CGFloat { (landscape ? 22 : 16) + safe.trailing }
    var canvasWidth: CGFloat { max(0, size.width - clipLeft - clipRight) }
    var canvasRect: CGRect { CGRect(x: clipLeft, y: clipTop, width: canvasWidth, height: max(0, size.height - clipTop - clipBottom)) }

    #if DEBUG
    static func verify() {
        let phone = PadMetrics(size: CGSize(width: 375, height: 812), safe: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))
        assert(phone.phone && phone.contentLeft >= phone.clipLeft, "Compact layout respects the safe area")
        let notch = PadMetrics(size: CGSize(width: 844, height: 390), safe: EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59))
        assert(notch.clipLeft == 59)
        assert(notch.contentLeft > notch.clipLeft, "Page content starts right of the clip edge")
        let wide = PadMetrics.waves(size: CGSize(width: 1194, height: 834), safe: EdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0))
        assert(wide.sideInspector && !wide.bottomPanel && wide.canvasRect.maxX == wide.size.width - wide.inspectorWidth, "Wide landscape puts the inspector beside the page")
        assert(wide.pageInset.right > wide.inspectorWidth, "The page stays clear of the inspector")
        let tall = PadMetrics.waves(size: CGSize(width: 834, height: 1194), safe: EdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0))
        assert(tall.bottomPanel && !tall.sideInspector && tall.canvasRect.maxY == tall.size.height - tall.panelHeight, "Portrait puts the voice panel below the page")
        let compact = PadMetrics.waves(size: phone.size, safe: phone.safe)
        assert(compact.bottomPanel && compact.canvasRect.height > 100, "A compact window keeps room for the page above the panel")
        let short = PadMetrics.waves(size: notch.size, safe: notch.safe)
        assert(short.slimDock && !short.sideInspector && short.canvasRect.height > 120, "A short landscape window uses the one-row dock and keeps the page usable")
        let stage = PadMetrics.waves(size: CGSize(width: 1000, height: 560), safe: EdgeInsets())
        assert(stage.slimDock && stage.panelHeight == 80, "A short Stage Manager window uses the one-row dock")
        WaveRoute.verify()
    }
    #endif
}

struct MarginLines: View {
    let x: CGFloat
    let double: Bool
    var top: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Theme.accent).frame(width: 2).offset(x: x)
            if double { Rectangle().fill(Theme.accent.opacity(0.35)).frame(width: 1).offset(x: x + 4) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
enum WindowInsets {
    static func merged(with insets: EdgeInsets) -> EdgeInsets {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        let w = window?.safeAreaInsets ?? .zero
        return EdgeInsets(
            top: max(insets.top, w.top),
            leading: max(insets.leading, w.left),
            bottom: max(insets.bottom, w.bottom),
            trailing: max(insets.trailing, w.right)
        )
    }
}
