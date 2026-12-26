import AppKit
import CatKit

/// A see-through, click-through window above everything, on every Space.
private final class Pane: NSPanel {
    init(_ size: NSSize, _ view: NSView) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = view
    }

    // Let her walk off the top edge instead of being pushed down by the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class Drawing: NSView {
    var paint: (CGContext) -> Void = { _ in }
    override func draw(_ dirtyRect: NSRect) {
        if let c = NSGraphicsContext.current?.cgContext { paint(c) }
    }
}

/// Watches the pointer, asks the brain what to do, and moves two small windows: the dot,
/// which tracks every display frame, and the cat, who follows it.
final class Overlay: NSObject {
    private var brain = Brain()
    private let settings: Settings
    private let dotView = Drawing(), catView = Drawing()
    private let dotPane: Pane, catPane: Pane
    private var link: CADisplayLink?
    private var monitors: [Any] = []
    private var volume: VolumeWatcher?
    private let load = LoadWatcher()

    private var senses = Senses()
    private var presses: [UInt32] = []
    private var lastTick = CACurrentMediaTime()
    private var lastPaint = 0.0, lastLook = 0.0
    private var clock = 0.0
    private var frame = Frame()
    private var calm = false
    private let dotSize = 96.0
    /// `CAT_DEMO=1` drives her along a made-up path, for checking her without touching the mouse.
    private let demo = ProcessInfo.processInfo.environment["CAT_DEMO"] != nil

    private static let buttons: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

    init(settings: Settings) {
        self.settings = settings
        dotPane = Pane(NSSize(width: dotSize, height: dotSize), dotView)
        catPane = Pane(NSSize(width: 100, height: 100), catView)
        super.init()
        dotView.paint = { [unowned self] in paintDot($0) }
        catView.paint = { [unowned self] in paintCat($0) }
        volume = VolumeWatcher { [weak self] in self?.senses.volumeChanged = true; self?.wake() }

        let types: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                            .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: types) { [weak self] in self?.felt($0) } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: types) { [weak self] in self?.felt($0); return $0 } as Any)

        let again: (Notification) -> Void = { [weak self] _ in
            guard let self, settings.on else { return }
            raise()
            SystemPointer.keepHidden()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: again)
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                  NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main, using: again)
        }
        apply()
    }

    private func raise() {
        stack()
        Layer.add([dotPane, catPane])
    }

    /// The dot shows even as it crosses her, except while her paws are on it.
    private func stack() {
        for pane in pawsOn ? [dotPane, catPane] : [catPane, dotPane] { pane.orderFrontRegardless() }
    }
    private var pawsOn = false

    /// Bring the windows in line with the settings.
    func apply() {
        brain.scale = settings.size
        brain.sleepAfter = settings.sleepAfter
        let b = Painter.window
        catPane.setContentSize(NSSize(width: ceil(b.width * settings.size), height: ceil(b.height * settings.size)))
        if settings.on {
            if link == nil {
                presses = Self.buttons.map(Self.count)
                lastTick = CACurrentMediaTime()
                link = dotView.displayLink(target: self, selector: #selector(tick))
                link?.add(to: .main, forMode: .common)
                calm = true
                wake()
            }
            tick()
            raise()
            if demo || settings.keepPointer { SystemPointer.show() } else { SystemPointer.hide() }
        } else {
            link?.invalidate(); link = nil
            dotPane.orderOut(nil); catPane.orderOut(nil)
            SystemPointer.show()
        }
        catView.needsDisplay = true; dotView.needsDisplay = true
    }

    func perform(_ m: Motion) {
        brain.perform(m)
        wake()
    }

    private static func count(_ t: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: t) }

    private func felt(_ e: NSEvent) {
        if e.type == .scrollWheel {
            senses.scroll += e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 10)
        }
        // Waiting for the next frame would make a click feel late, and the first move sticky.
        if calm || [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(e.type) { wake(); if settings.on { tick() } }
    }

    /// Full frame rate while anything is happening. Otherwise only look out for something to
    /// react to, and draw her breathing a third as often.
    private func wake() { pace(calm: false) }
    private func pace(calm now: Bool) {
        guard now != calm else { return }
        calm = now
        link?.preferredFrameRateRange = now
            ? CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
            : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    }

    /// Something has happened since the last frame. Cheap enough to ask all the time.
    private func stirred() -> Bool {
        demo || senses.scroll != 0 || senses.volumeChanged || NSEvent.mouseLocation != senses.pointer || Self.buttons.map(Self.count) != presses
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = now - lastTick
        guard dt > 0.001, !calm || dt > 1.0 / 25 || stirred() else { return }
        lastTick = now
        clock += min(dt, 0.1)

        senses.pointer = demo ? demoPointer() : NSEvent.mouseLocation
        senses.screen = (NSScreen.screens.first { NSMouseInRect(senses.pointer, $0.frame, false) } ?? NSScreen.main)?.frame ?? senses.screen
        if !demo {
            senses.held = CGEventSource.buttonState(.combinedSessionState, button: .left)
            let counts = Self.buttons.map(Self.count)
            senses.left = Int(counts[0] &- presses[0]); senses.right = Int(counts[1] &- presses[1]); senses.middle = Int(counts[2] &- presses[2])
            presses = counts
        }
        senses.busy = load.busy
        frame = brain.step(senses, dt: dt)
        let press = held + ((senses.held ? 1 : 0) - held) * (1 - exp(-dt * 30))
        let dotChanged = frame.yarn != nil || hadYarn || abs(press - held) > 0.002 || abs(frame.pose.jolt - jolt) > 0.002
        held = press; jolt = frame.pose.jolt; hadYarn = frame.yarn != nil
        senses.scroll = 0; senses.volumeChanged = false

        // Whole pixels, or the dot shimmers.
        let k = dotPane.backingScaleFactor
        func snap(_ v: Double) -> Double { (v * k).rounded() / k }
        dotPane.setFrameOrigin(NSPoint(x: snap(senses.pointer.x - dotSize / 2), y: snap(senses.pointer.y - dotSize / 2)))
        catPane.setFrameOrigin(NSPoint(x: snap(frame.at.x + Painter.window.minX * settings.size), y: snap(frame.at.y + Painter.window.minY * settings.size)))
        if pawsOn != (frame.striking || frame.yarn != nil) { pawsOn.toggle(); stack() }
        if dotChanged { dotView.needsDisplay = true }
        // A smack is over in a few frames, so it gets all of them.
        if now - lastPaint > 1.0 / 70 || frame.striking { lastPaint = now; catView.needsDisplay = true }
        if now - lastLook > 0.25 { lastLook = now; SystemPointer.keepHidden() }
        pace(calm: frame.resting)
    }
    private var held = 0.0, jolt = 0.0, hadYarn = false

    private func paintCat(_ c: CGContext) {
        let s = settings.size, b = Painter.window
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -b.minX, y: -b.minY)
        Painter.draw(frame.pose, coat: settings.coat, clock: clock, in: c, cell: max(1, min(1.8, 1.1 / s)))
    }

    private func paintDot(_ c: CGContext) {
        let mid = CGPoint(x: dotSize / 2, y: dotSize / 2), s = settings.size / 0.62
        if let y = frame.yarn {
            let r = min(9 * s, 14) * y.size
            Painter.yarn(in: c, at: CGPoint(x: mid.x + y.side * r * 1.15, y: mid.y + r * 0.45), radius: r, turn: y.turn, side: y.side)
        }
        // The normal pointer marks the spot itself.
        if !settings.keepPointer { Painter.dot(in: c, at: mid, radius: 3.3 - 0.7 * held, coat: settings.coat, jolt: jolt) }
    }

    private func demoPointer() -> CGPoint {
        let f = NSScreen.main!.frame, t = clock.truncatingRemainder(dividingBy: 12)
        let mid = CGPoint(x: f.midX, y: f.midY)
        senses.left = 0; senses.held = t > 5 && t < 7.5
        if t > 5, t - 0.05 < 5 { senses.left = 1 }
        switch t {
        case ..<4: return CGPoint(x: mid.x + 420 * sin(t * 1.6), y: mid.y + 160 * sin(t * 0.8))
        case ..<5: return CGPoint(x: mid.x + 420 * sin(6.4), y: mid.y + 160 * sin(3.2))
        case ..<7.5: return CGPoint(x: mid.x + 49 + (t - 5) * 160, y: mid.y - 9)
        default: return CGPoint(x: mid.x + 449, y: mid.y - 9)
        }
    }
}
