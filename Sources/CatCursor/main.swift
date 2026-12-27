import AppKit
import CatKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private var overlay: Overlay!
    private var item: NSStatusItem!
    private var hotKey: HotKey!
    private var window: NSWindow?
    private var awake: NSObjectProtocol?

    func applicationDidFinishLaunching(_: Notification) {
        // Otherwise App Nap slows her down whenever another app is in front.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Drawing the pointer")
        overlay = Overlay(settings: settings)
        settings.changed = { [weak self] in self?.overlay.apply() }
        hotKey = HotKey { [weak self] in self?.toggle() }
        settings.listen = { [weak self] in self?.hotKey.listen(for: $0) ?? true }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Painter.menuIcon()
        item.button?.setAccessibilityLabel("My Cat Cursor")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        if !UserDefaults.standard.bool(forKey: "met") || CommandLine.arguments.contains("--settings") {
            UserDefaults.standard.set(true, forKey: "met")
            openSettings()
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool { openSettings(); return false }
    func applicationWillTerminate(_: Notification) { SystemPointer.show() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = menu.addItem(withTitle: settings.on ? "Use Normal Pointer" : "Use Cat Cursor", action: #selector(toggle), keyEquivalent: "")
        toggle.target = self
        if let s = settings.shortcut, s.key.count == 1 { toggle.keyEquivalent = s.key.lowercased(); toggle.keyEquivalentModifierMask = s.flags }
        let sizes = NSMenu()
        for (i, s) in Settings.sizes.enumerated() {
            let choice = sizes.addItem(withTitle: "\(s.name) (\(Int(s.times * 100))%)", action: #selector(resize), keyEquivalent: "")
            choice.target = self; choice.tag = i
            choice.state = settings.times == s.times ? .on : .off
        }
        menu.addItem(withTitle: "Size", action: nil, keyEquivalent: "").submenu = sizes
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit My Cat Cursor", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func toggle() { settings.on.toggle() }
    @objc private func resize(_ choice: NSMenuItem) { settings.times = Settings.sizes[choice.tag].times }

    @objc private func openSettings() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings) { [weak self] in self?.overlay.perform($0) }))
            w.title = "My Cat Cursor"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.titlebarAppearsTransparent = true
            w.backgroundColor = NSColor(white: 0.915, alpha: 1)
            w.appearance = NSAppearance(named: .aqua)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            // Her previews stop drawing when nobody can see them.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in self?.window = nil }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

let args = CommandLine.arguments
if args.count > 2, args[1] == "--sheet" {
    try Sheet.png(coat: args.count > 3 ? .named(args[3]) : Coat.all[0]).write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--turning" {
    try Sheet.turning().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--headings" {
    try Sheet.headings().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--hitting" {
    try Sheet.hitting().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--following" {
    try Sheet.following().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--dashing" {
    try Sheet.dashing().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--pacing" {
    try Sheet.pacing().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 2, args[1] == "--creeping" {
    try Sheet.creeping().write(to: URL(fileURLWithPath: args[2]))
} else if args.count > 3, args[1] == "--icon", let side = Int(args[2]) {
    try Painter.appIcon(side).write(to: URL(fileURLWithPath: args[3]))
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
