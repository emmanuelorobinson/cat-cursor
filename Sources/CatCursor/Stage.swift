import AppKit
import CatKit
import IOSurface

/// Where she and the dot are drawn: one see-through, click-through window over each screen,
/// which never moves. They are pictures sliding about inside it.
///
/// Giving each of them a small window of its own and moving that sounds lighter, but for the
/// first seconds of a video macOS makes every window move wait, up to a quarter of a second
/// each, and she stuttered.
final class Stage {
    private final class Pane: NSPanel {
        let cat = CALayer(), dot = CALayer()

        init(over screen: NSScreen) {
            super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
            ignoresMouseEvents = true
            isReleasedWhenClosed = false
            hidesOnDeactivate = false
            animationBehavior = .none
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
            collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let host = NSView()
            host.layer = CALayer()
            host.wantsLayer = true
            contentView = host
            for l in [cat, dot] { l.anchorPoint = .zero; host.layer!.addSublayer(l) }
            setFrame(screen.frame, display: false)
        }

        // Cover the menu bar too, instead of being pushed down by it.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private var panes: [Pane] = []
    private var catPicture = Picture(), dotPicture = Picture()
    /// The finest of the screens: what she is drawn for.
    private var fineness = 2.0

    /// Cover every screen there is, in front of everything.
    func show() {
        let screens = NSScreen.screens
        if panes.map(\.frame) != screens.map(\.frame) {
            close()
            panes = screens.map(Pane.init)
        }
        fineness = Double(screens.map(\.backingScaleFactor).max() ?? 2)
        for p in panes { p.orderFrontRegardless() }
        Layer.add(panes)
    }

    func close() {
        for p in panes { p.orderOut(nil) }
        panes = []
    }

    /// Put both where they belong, and any that need it drawn anew, all at once.
    /// `cat` and `dot` are in screen points; `pawsOn` puts her in front of the dot.
    /// False if a picture that was asked for has to wait for the next frame.
    @discardableResult
    func set(cat: CGRect, dot: CGRect, pawsOn: Bool, paintCat: ((CGContext) -> Void)?, paintDot: ((CGContext) -> Void)?) -> Bool {
        let newCat = paintCat.flatMap { catPicture.draw(cat.size, fineness, $0) }
        let newDot = paintDot.flatMap { dotPicture.draw(dot.size, fineness, $0) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for p in panes {
            for (layer, box, new) in [(p.cat, cat, newCat), (p.dot, dot, newDot)] {
                // Whole pixels, or the dot shimmers.
                let k = p.backingScaleFactor
                func snap(_ v: Double) -> Double { (v * k).rounded() / k }
                layer.bounds.size = box.size
                layer.position = CGPoint(x: snap(box.minX - p.frame.minX), y: snap(box.minY - p.frame.minY))
                if let new { layer.contents = new }
            }
            p.dot.zPosition = pawsOn ? -1 : 1
        }
        CATransaction.commit()
        return (paintCat == nil || newCat != nil) && (paintDot == nil || newDot != nil)
    }
}

/// Something redrawn many times a second, into a few buffers used in turn, so that drawing
/// never waits for the screen to be done with the last one.
private struct Picture {
    private var buffers: [IOSurface] = []
    private var pixels = (wide: 0, high: 0)
    private var latest: IOSurface?

    /// Nil if every buffer is still being shown: skip this one, the next frame is close behind.
    mutating func draw(_ size: CGSize, _ fineness: Double, _ paint: (CGContext) -> Void) -> IOSurface? {
        let want = (wide: Int((size.width * fineness).rounded(.up)), high: Int((size.height * fineness).rounded(.up)))
        if want != pixels { buffers = []; latest = nil; pixels = want }
        guard let s = buffers.first(where: { $0 !== latest && !$0.isInUse }) ?? another() else { return nil }
        s.lock(options: [], seed: nil)
        defer { s.unlock(options: [], seed: nil) }
        guard let c = CGContext(data: s.baseAddress, width: want.wide, height: want.high, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow,
                                space: Self.colors, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.clear(CGRect(x: 0, y: 0, width: want.wide, height: want.high))
        c.scaleBy(x: fineness, y: fineness)
        paint(c)
        latest = s
        return s
    }

    private static let colors = CGColorSpace(name: CGColorSpace.sRGB)!

    private mutating func another() -> IOSurface? {
        guard buffers.count < 5, pixels.wide > 0, pixels.high > 0,
              let s = IOSurface(properties: [.width: pixels.wide, .height: pixels.high, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        if let p = Self.colors.copyPropertyList() { IOSurfaceSetValue(s, kIOSurfaceColorSpace, p) }
        buffers.append(s)
        return s
    }
}
