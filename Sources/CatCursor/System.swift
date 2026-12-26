import AppKit
import AudioToolbox
import Carbon.HIToolbox
import CatKit
import CoreAudio

/// The private WindowServer calls she needs, looked up at run time.
private enum Server {
    static func find<T>(_ name: String, as _: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) }
    }
    static let connection: Int32? = find("_CGSDefaultConnection", as: (@convention(c) () -> Int32).self)?()
}

/// Hides the system pointer even while other apps are in front. macOS has no public way to
/// do that, so this uses a private WindowServer property: if Apple removes it, the pointer
/// simply stays visible. The hide belongs to this process, so quitting or crashing always
/// brings the pointer back.
enum SystemPointer {
    private static var hidden = false
    private static let isVisible = Server.find("CGCursorIsVisible", as: (@convention(c) () -> UInt32).self)

    private static func allow() -> Bool {
        guard let id = Server.connection,
              let set = Server.find("CGSSetConnectionProperty", as: (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self) else { return false }
        return set(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }

    static func hide() {
        guard !hidden, allow() else { return }
        hidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
    }

    static func show() {
        guard hidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        hidden = false
    }

    /// macOS sometimes brings the pointer back by itself. Hide it again if so.
    static func keepHidden() {
        guard hidden, let isVisible, isVisible() != 0 else { return }
        show(); hide()
    }
}

/// A layer of its own above every desktop. Ordinary windows, even ones on all desktops, are
/// taken off screen while one desktop slides to the next, which made her freeze and then jump.
/// Private too: without it she is merely an ordinary window again.
enum Layer {
    private static let space: UInt64? = {
        guard let id = Server.connection,
              let create = Server.find("CGSSpaceCreate", as: (@convention(c) (Int32, Int, CFDictionary?) -> UInt64).self),
              let level = Server.find("CGSSpaceSetAbsoluteLevel", as: (@convention(c) (Int32, UInt64, Int32) -> Int32).self),
              let show = Server.find("CGSShowSpaces", as: (@convention(c) (Int32, CFArray) -> Int32).self) else { return nil }
        let space = create(id, 1, nil)
        guard space != 0 else { return nil }
        // Above password prompts (200), below the lock screen (300).
        _ = level(id, space, 250)
        _ = show(id, [space] as CFArray)
        return space
    }()

    static func add(_ windows: [NSWindow]) {
        guard let id = Server.connection, let space,
              let add = Server.find("CGSAddWindowsToSpaces", as: (@convention(c) (Int32, CFArray, CFArray) -> Int32).self) else { return }
        _ = add(id, windows.map(\.windowNumber) as CFArray, [space] as CFArray)
    }
}

/// One shortcut that works whichever app is in front. Needs no permission.
final class HotKey {
    private let pressed: () -> Void
    private var key: EventHotKeyRef?, handler: EventHandlerRef?

    init(_ pressed: @escaping () -> Void) {
        self.pressed = pressed
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().pressed()
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// False when macOS will not let us have it.
    @discardableResult
    func listen(for s: Shortcut?) -> Bool {
        if let key { UnregisterEventHotKey(key); self.key = nil }
        guard let s else { return true }
        return RegisterEventHotKey(UInt32(s.code), s.carbon, EventHotKeyID(signature: 0x43415443, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }

    deinit {
        listen(for: nil)
        if let handler { RemoveEventHandler(handler) }
    }
}

/// Calls back whenever the output volume or mute changes, on whichever device is current.
final class VolumeWatcher {
    private let changed: () -> Void
    private var device = AudioObjectID(kAudioObjectUnknown)
    private lazy var onVolume: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
    private static let watched = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in self?.follow() }
        follow()
    }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func follow() {
        for s in Self.watched where device != kAudioObjectUnknown {
            var a = Self.address(s, kAudioDevicePropertyScopeOutput)
            AudioObjectRemovePropertyListenerBlock(device, &a, .main, onVolume)
        }
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device) == noErr else { return }
        for s in Self.watched {
            var a = Self.address(s, kAudioDevicePropertyScopeOutput)
            if AudioObjectHasProperty(device, &a) { AudioObjectAddPropertyListenerBlock(device, &a, .main, onVolume) }
        }
    }
}

/// True once the whole machine has been working hard for a few seconds.
final class LoadWatcher {
    private(set) var busy = false
    private var last: (used: Double, total: Double)?
    private var hot = 0
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.sample() }
        timer?.tolerance = 0.5
    }

    private func sample() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return }
        let t = info.cpu_ticks
        let used = Double(t.0) + Double(t.1) + Double(t.3), total = used + Double(t.2)
        if let l = last, total > l.total {
            hot = (used - l.used) / (total - l.total) > 0.85 ? min(hot + 1, 4) : max(hot - 1, 0)
            busy = busy ? hot > 0 : hot >= 3
        }
        last = (used, total)
    }
}
