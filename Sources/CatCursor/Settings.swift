import CatKit
import ServiceManagement
import SwiftUI

final class Settings: ObservableObject {
    private let store = UserDefaults.standard
    var changed: () -> Void = {}
    /// Told what to listen for; answers whether it can.
    var listen: (Shortcut?) -> Bool = { _ in true } { didSet { listenAgain() } }

    @Published var on: Bool { didSet { store.set(on, forKey: "on"); changed() } }
    /// Leave the normal pointer showing instead of the dot.
    @Published var keepPointer: Bool { didSet { store.set(keepPointer, forKey: "keepPointer"); changed() } }
    /// How big she is on screen, from `smallest` to `biggest`; 1 is how she was drawn.
    @Published var size: Double { didSet { store.set(size, forKey: "size"); changed() } }
    @Published var coatName: String { didSet { store.set(coatName, forKey: "coat"); changed() } }
    @Published var sleepAfter: Double { didSet { store.set(sleepAfter, forKey: "sleepAfter"); changed() } }
    /// Turns the cat on and off from anywhere. None if cleared.
    @Published var shortcut: Shortcut? {
        didSet { store.set((try? JSONEncoder().encode(shortcut)) ?? Data(), forKey: "shortcut"); listenAgain() }
    }
    /// While a new one is being chosen the old one must not go off.
    @Published var recording = false { didSet { listenAgain() } }
    @Published private(set) var shortcutProblem: String?
    @Published private(set) var atLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var loginProblem: String?

    var coat: Coat { .named(coatName) }

    static let normal = 0.62, smallest = 0.5, biggest = 3.0
    static let sizes: [(name: String, times: Double)] = [("Tiny", 0.5), ("Small", 0.75), ("Normal", 1), ("Large", 1.5), ("Huge", 2), ("Giant", 3)]
    /// Her size as people think of it: so many times normal, in steps of a twentieth.
    var times: Double {
        get { (size / Self.normal * 20).rounded() / 20 }
        set { size = min(Self.biggest, max(Self.smallest, (newValue * 20).rounded() / 20)) * Self.normal }
    }

    init() {
        store.register(defaults: ["on": true, "keepPointer": false, "size": Self.normal, "coat": "Black", "sleepAfter": 30.0])
        on = store.bool(forKey: "on")
        keepPointer = store.bool(forKey: "keepPointer")
        size = min(Self.biggest * Self.normal, max(Self.smallest * Self.normal, store.double(forKey: "size")))
        coatName = store.string(forKey: "coat") ?? "Black"
        sleepAfter = max(5, store.double(forKey: "sleepAfter"))
        shortcut = store.data(forKey: "shortcut").map { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    private func listenAgain() {
        let ok = listen(recording ? nil : shortcut)
        shortcutProblem = ok ? nil : "Another app is using \(shortcut?.text ?? "that"). Choose something else."
    }

    func setAtLogin(_ want: Bool) {
        do {
            if want { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = "macOS refused: \(error.localizedDescription)"
        }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Click it, press the keys. Escape leaves it as it was.
private struct Recorder: View {
    @ObservedObject var settings: Settings
    @State private var monitor: Any?
    @State private var refused = false

    var body: some View {
        HStack(spacing: 6) {
            Button { settings.recording ? stop() : start() } label: {
                Text(settings.recording ? (refused ? "Add ⌃, ⌥ or ⌘" : "Press the keys…") : settings.shortcut?.text ?? "Choose…").frame(minWidth: 92)
            }
            .accessibilityLabel("Shortcut").accessibilityValue(settings.shortcut?.text ?? "None")
            if settings.shortcut != nil, !settings.recording {
                Button { settings.shortcut = nil } label: { Image(systemName: "xmark.circle.fill").opacity(0.45) }
                    .buttonStyle(.plain).help("No shortcut").accessibilityLabel("Remove shortcut")
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        refused = false
        settings.recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53, e.modifierFlags.intersection([.control, .option, .command]).isEmpty { stop(); return nil }
            if let s = Shortcut(code: e.keyCode, flags: e.modifierFlags, typed: e.charactersIgnoringModifiers ?? "") {
                settings.shortcut = s
                stop()
            } else { refused = true }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if settings.recording { settings.recording = false }
    }
}

private struct Cat: View {
    let motion: Motion
    let coat: Coat
    /// Many cats at full speed would slow down the one that matters: the pointer.
    var rate = 20.0
    @State private var performer = Performer()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / rate)) { time in
            Canvas { context, size in
                context.withCGContext { c in
                    let b = Painter.sideOn, clock = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86400)
                    let k = size.width / b.width
                    c.translateBy(x: size.width / 2, y: size.height + b.minY * k)
                    c.scaleBy(x: k, y: -k)
                    performer.draw(motion, coat: coat, clock: clock, in: c, cell: max(0.6, 1.1 / k))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let perform: (Motion) -> Void
    @State private var showing = Motion.sit

    private let ink = Color(red: 0.05, green: 0.05, blue: 0.05)
    private let card = Color(red: 0.965, green: 0.965, blue: 0.95)
    private let gold = Color(cgColor: Painter.mustard)
    private static let states: [(String, Motion)] = [
        ("Move", .walk), ("Left click", .pawLeft), ("Right click", .pawRight), ("Middle click", .pawBoth), ("Drag", .drag),
        ("Scroll", .roll), ("Volume", .meow), ("Shake gently", .purr), ("Shake hard", .dizzy), ("Busy Mac", .loading), ("Rest", .sleep),
    ]

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 28) {
                controls.frame(width: 320)
                hero.frame(maxWidth: .infinity)
            }
            strip
        }
        .padding(EdgeInsets(top: 20, leading: 30, bottom: 22, trailing: 30))
        .frame(width: 900)
        .background(Color(white: 0.915))
        .foregroundStyle(ink)
        .tint(gold)
        .environment(\.colorScheme, .light)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your cat, your cursor").font(.system(size: 27, weight: .bold, design: .rounded))
            Text(settings.keepPointer ? "She follows your normal pointer." : "The dot is the exact spot you click.").foregroundStyle(ink.opacity(0.65))
            VStack(alignment: .leading, spacing: 14) {
                row("Cat cursor") { Toggle("Cat cursor", isOn: $settings.on).toggleStyle(.switch).labelsHidden() }
                row("Turn on or off") { Recorder(settings: settings) }
                if let problem = settings.shortcutProblem { Text(problem).font(.callout).foregroundStyle(.red) }
                row("Pointer") {
                    Picker("Pointer", selection: $settings.keepPointer) {
                        Text("Black dot").tag(false)
                        Text("Normal").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                row("Size") {
                    HStack(spacing: 8) {
                        // Halves and doubles are as far apart to the eye, so they are on the slider.
                        Slider(value: Binding { log2(settings.times) } set: { settings.times = exp2($0) },
                               in: log2(Settings.smallest)...log2(Settings.biggest)) { Text("Size") }
                            minimumValueLabel: { Image(systemName: "cat.fill").font(.system(size: 9)) }
                            maximumValueLabel: { Image(systemName: "cat.fill").font(.system(size: 17)) }
                            .labelsHidden().frame(width: 165).accessibilityValue("\(percent) percent")
                        Text("\(percent)%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                row("Coat") {
                    HStack(spacing: 8) {
                        ForEach(Coat.all, id: \.name) { coat in
                            Button { settings.coatName = coat.name } label: {
                                Circle().fill(Color(nsColor: coat.swatch)).frame(width: 20, height: 20)
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(settings.coatName == coat.name ? gold : .clear, lineWidth: 2.5))
                            }
                            .buttonStyle(.plain).help(coat.name).accessibilityLabel(coat.name)
                            .accessibilityAddTraits(settings.coatName == coat.name ? .isSelected : [])
                        }
                    }
                }
                row("Falls asleep after") {
                    Picker("Falls asleep after", selection: $settings.sleepAfter) {
                        Text("10 seconds").tag(10.0)
                        Text("30 seconds").tag(30.0)
                        Text("1 minute").tag(60.0)
                        Text("5 minutes").tag(300.0)
                    }
                    .labelsHidden().fixedSize()
                }
                row("Open at login") {
                    Toggle("Open at login", isOn: Binding { settings.atLogin } set: { settings.setAtLogin($0) })
                        .toggleStyle(.switch).labelsHidden()
                }
                if let problem = settings.loginProblem { Text(problem).font(.callout).foregroundStyle(.red) }
            }
            .padding(18)
            .background(card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var percent: Int { Int((settings.times * 100).rounded()) }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title).fontWeight(.semibold); Spacer(); control() }.frame(minHeight: 26)
    }

    private var hero: some View {
        ZStack(alignment: .bottom) {
            Ellipse().fill(gold).frame(width: 370, height: 128)
            Cat(motion: showing, coat: settings.coat, rate: 60).frame(width: 380, height: 353).padding(.bottom, 20)
        }
        .frame(height: 330, alignment: .bottom)
    }

    private var strip: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Self.states, id: \.0) { name, motion in
                Button {
                    showing = motion
                    perform(motion)
                } label: {
                    VStack(spacing: 2) {
                        Cat(motion: motion, coat: settings.coat).frame(width: 76, height: 71)
                        Text(name).font(.system(size: 11, weight: showing == motion ? .bold : .medium)).lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show \(name.lowercased())")
            }
        }
    }
}
