// Sazo — turns your trackpad's edges into controls, with a settings window.

import Cocoa
import SwiftUI
import ServiceManagement

// MARK: - Actions

enum EdgeAction: String, CaseIterable, Identifiable {
    case off, volume, brightness, keyboardLight, tracks
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Nothing"
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .keyboardLight: return "Keyboard light"
        case .tracks: return "Next / previous track"
        }
    }
}

enum CornerAction: String, CaseIterable, Identifiable {
    case mute, playPause
    var id: String { rawValue }
    var title: String { self == .mute ? "Mute" : "Play / pause" }
}

// MARK: - Settings (saved automatically)

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var leftAction: EdgeAction { didSet { d.set(leftAction.rawValue, forKey: "left") } }
    @Published var rightAction: EdgeAction { didSet { d.set(rightAction.rawValue, forKey: "right") } }
    @Published var topAction: EdgeAction { didSet { d.set(topAction.rawValue, forKey: "top") } }
    @Published var bottomAction: EdgeAction { didSet { d.set(bottomAction.rawValue, forKey: "bottom") } }
    @Published var cornerEnabled: Bool { didSet { d.set(cornerEnabled, forKey: "cornerEnabled") } }
    @Published var cornerAction: CornerAction { didSet { d.set(cornerAction.rawValue, forKey: "corner") } }
    @Published var ticks: Bool { didSet { d.set(ticks, forKey: "ticks") } }
    @Published var sensitivity: Double { didSet { d.set(sensitivity, forKey: "sensitivity") } }
    @Published var edgeWidth: Double { didSet { d.set(edgeWidth, forKey: "edgeWidth") } }

    static let defaults: [String: Any] = [
        "enabled": true, "left": EdgeAction.brightness.rawValue, "right": EdgeAction.volume.rawValue,
        "top": EdgeAction.keyboardLight.rawValue, "bottom": EdgeAction.tracks.rawValue,
        "cornerEnabled": true, "corner": CornerAction.mute.rawValue, "ticks": true,
        "sensitivity": 1.0, "edgeWidth": 0.06,
    ]

    private init() {
        d.register(defaults: Settings.defaults)
        enabled = d.bool(forKey: "enabled")
        leftAction = EdgeAction(rawValue: d.string(forKey: "left") ?? "") ?? .brightness
        rightAction = EdgeAction(rawValue: d.string(forKey: "right") ?? "") ?? .volume
        topAction = EdgeAction(rawValue: d.string(forKey: "top") ?? "") ?? .keyboardLight
        bottomAction = EdgeAction(rawValue: d.string(forKey: "bottom") ?? "") ?? .tracks
        cornerEnabled = d.bool(forKey: "cornerEnabled")
        cornerAction = CornerAction(rawValue: d.string(forKey: "corner") ?? "") ?? .mute
        ticks = d.bool(forKey: "ticks")
        sensitivity = d.double(forKey: "sensitivity")
        edgeWidth = d.double(forKey: "edgeWidth")
    }

    func reset() {
        for key in Settings.defaults.keys { d.removeObject(forKey: key) }
        enabled = true; leftAction = .brightness; rightAction = .volume
        topAction = .keyboardLight; bottomAction = .tracks
        cornerEnabled = true; cornerAction = .mute; ticks = true
        sensitivity = 1.0; edgeWidth = 0.06
    }
}

// MARK: - System keys (same as pressing the real keys, so you get the normal on-screen display)

enum MediaKey {
    static let volumeUp: Int32 = 0, volumeDown: Int32 = 1, mute: Int32 = 7
    static let playPause: Int32 = 16, next: Int32 = 17, previous: Int32 = 18
    static let lightUp: Int32 = 21, lightDown: Int32 = 22

    static func press(_ key: Int32) {
        for isDown in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: isDown ? 0xa00 : 0xb00)
            let data1 = Int((key << 16) | ((isDown ? 0xa : 0xb) << 8))
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

func tick() {
    guard Settings.shared.ticks else { return }
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
}

// MARK: - Gesture logic

enum Zone { case left, right, top, bottom, corner }

enum Feel {
    static let cornerSize: Float = 0.12
    static let startDistance: Float = 0.025
    static let doubleTapWindow: Double = 0.45
    static let maxTapTime: Double = 0.30
}

final class Touch {
    let device: UInt
    let id: Int32
    let startX: Float, startY: Float
    var lastX: Float, lastY: Float
    let startTime: Double
    var zone: Zone
    var active = false
    var accumulated: Float = 0
    var swiped = false
    let cursorHome: CGPoint

    init(device: UInt, id: Int32, x: Float, y: Float, zone: Zone) {
        self.device = device; self.id = id
        startX = x; startY = y; lastX = x; lastY = y
        startTime = ProcessInfo.processInfo.systemUptime
        self.zone = zone
        cursorHome = CGEvent(source: nil)?.location ?? .zero
    }
}

final class EdgeController {
    private var touch: Touch?
    private var waitForLift = false
    private var lastCornerTap: Double = 0
    private var s: Settings { Settings.shared }

    func frame(device: UInt, touches: [RimTouch]) {
        guard s.enabled else { if touch != nil { finish(cancelled: true) }; return }
        let down = touches.filter { $0.state == 4 || $0.state == 5 }

        if let t = touch {
            guard t.device == device else { return }
            if down.count > 1 { finish(cancelled: true); return }
            guard let f = down.first(where: { $0.identifier == t.id }) else { finish(cancelled: false); return }
            move(t, x: f.x, y: f.y)
            return
        }

        if down.isEmpty { waitForLift = false; return }
        if waitForLift { return }
        guard down.count == 1, let f = down.first, let zone = zoneFor(x: f.x, y: f.y) else {
            waitForLift = true
            return
        }
        touch = Touch(device: device, id: f.identifier, x: f.x, y: f.y, zone: zone)
    }

    private func action(_ zone: Zone) -> EdgeAction {
        switch zone {
        case .left: return s.leftAction
        case .right: return s.rightAction
        case .top: return s.topAction
        case .bottom: return s.bottomAction
        case .corner: return .off
        }
    }

    private func zoneFor(x: Float, y: Float) -> Zone? {
        let w = Float(s.edgeWidth)
        if s.cornerEnabled && x > 1 - Feel.cornerSize && y > 1 - Feel.cornerSize { return .corner }
        if x < w && s.leftAction != .off { return .left }
        if x > 1 - w && s.rightAction != .off { return .right }
        if y > 1 - w && s.topAction != .off { return .top }
        if y < w && s.bottomAction != .off { return .bottom }
        return nil
    }

    private func move(_ t: Touch, x: Float, y: Float) {
        let w = Float(s.edgeWidth)
        if !t.active {
            let mx = x - t.startX, my = y - t.startY
            let d = Feel.startDistance
            var zone = t.zone

            if zone == .corner {
                if t.startX > 1 - w && s.rightAction != .off && abs(my) >= d && abs(my) > abs(mx) { zone = .right }
                else if t.startY > 1 - w && s.topAction != .off && abs(mx) >= d && abs(mx) > abs(my) { zone = .top }
                else if abs(mx) > d || abs(my) > d { giveUp(); return }
                else { return }
            }

            switch zone {
            case .left, .right:
                if abs(my) >= d && abs(my) > 2 * abs(mx) { activate(t, zone: zone, x: x, y: y) }
                else if abs(mx) > d * 1.6 { giveUp() }
            case .top, .bottom:
                if abs(mx) >= d && abs(mx) > 2 * abs(my) { activate(t, zone: zone, x: x, y: y) }
                else if abs(my) > d * 1.6 { giveUp() }
            case .corner:
                break
            }
            return
        }

        let dx = x - t.lastX, dy = y - t.lastY
        t.lastX = x; t.lastY = y
        let vertical = (t.zone == .left || t.zone == .right)
        t.accumulated += vertical ? dy : dx
        let sens = Float(max(0.3, s.sensitivity))

        switch action(t.zone) {
        case .volume:
            steps(t, size: 0.05 / sens) { up in MediaKey.press(up ? MediaKey.volumeUp : MediaKey.volumeDown) }
        case .brightness:
            steps(t, size: 0.05 / sens) { up in
                let b = rim_get_brightness()
                if b >= 0 { _ = rim_set_brightness(b + (up ? 1.0 / 16.0 : -1.0 / 16.0)) }
            }
        case .keyboardLight:
            steps(t, size: 0.06 / sens) { up in MediaKey.press(up ? MediaKey.lightUp : MediaKey.lightDown) }
        case .tracks:
            if !t.swiped && abs(t.accumulated) >= 0.20 / sens {
                t.swiped = true
                MediaKey.press(t.accumulated > 0 ? MediaKey.next : MediaKey.previous)
                tick()
            }
        case .off:
            break
        }
    }

    private func steps(_ t: Touch, size: Float, action: (Bool) -> Void) {
        while t.accumulated >= size { t.accumulated -= size; action(true); tick() }
        while t.accumulated <= -size { t.accumulated += size; action(false); tick() }
    }

    private func activate(_ t: Touch, zone: Zone, x: Float, y: Float) {
        t.zone = zone
        t.active = true
        t.lastX = x; t.lastY = y
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        CGWarpMouseCursorPosition(t.cursorHome)
        CGAssociateMouseAndMouseCursorPosition(0)
        tick()
    }

    private func giveUp() {
        touch = nil
        waitForLift = true
    }

    private func finish(cancelled: Bool) {
        guard let t = touch else { return }
        if t.active { CGAssociateMouseAndMouseCursorPosition(1) }

        if !cancelled && !t.active && t.zone == .corner {
            let now = ProcessInfo.processInfo.systemUptime
            if now - t.startTime <= Feel.maxTapTime {
                if now - lastCornerTap <= Feel.doubleTapWindow {
                    MediaKey.press(s.cornerAction == .mute ? MediaKey.mute : MediaKey.playPause)
                    tick()
                    lastCornerTap = 0
                } else {
                    lastCornerTap = now
                }
            }
        }
        touch = nil
        if cancelled { waitForLift = true }
    }
}

enum Shared {
    static let controller = EdgeController()
}

let touchCallback: RimTouchCallback = { device, pointer, count, _ in
    let touches = pointer.map { Array(UnsafeBufferPointer(start: $0, count: Int(count))) } ?? []
    DispatchQueue.main.async {
        Shared.controller.frame(device: UInt(device), touches: touches)
    }
}

// MARK: - Settings window

struct TrackpadDiagram: View {
    @ObservedObject var s: Settings

    private func bar(_ on: Bool, vertical: Bool) -> some View {
        Capsule()
            .fill(on ? Color.accentColor : Color.secondary.opacity(0.15))
            .frame(width: vertical ? 5 : nil, height: vertical ? nil : 5)
    }

    private func label(_ a: EdgeAction) -> some View {
        Text(a.title)
            .font(.caption.weight(.medium))
            .foregroundStyle(a == .off ? Color.secondary : Color.primary)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.secondary.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.35)))

            VStack { bar(s.topAction != .off, vertical: false).padding(.horizontal, 40); Spacer()
                     bar(s.bottomAction != .off, vertical: false).padding(.horizontal, 40) }
                .padding(.vertical, 7)
            HStack { bar(s.leftAction != .off, vertical: true).padding(.vertical, 30); Spacer()
                     bar(s.rightAction != .off, vertical: true).padding(.vertical, 30) }
                .padding(.horizontal, 7)

            VStack {
                label(s.topAction)
                Spacer()
                HStack { label(s.leftAction); Spacer(); label(s.rightAction) }
                Spacer()
                label(s.bottomAction)
            }
            .padding(18)

            if s.cornerEnabled {
                VStack { HStack { Spacer()
                    Image(systemName: "hand.tap.fill").font(.caption).foregroundStyle(Color.accentColor)
                }; Spacer() }
                .padding(14)
            }
        }
        .frame(height: 170)
        .padding(.vertical, 4)
    }
}

struct SettingsView: View {
    @ObservedObject var s = Settings.shared
    @State private var loginOn = SMAppService.mainApp.status == .enabled
    @State private var trusted = AXIsProcessTrusted()
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private func picker(_ title: String, _ value: Binding<EdgeAction>) -> some View {
        Picker(title, selection: value) {
            ForEach(EdgeAction.allCases) { Text($0.title).tag($0) }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Sazo is on", isOn: $s.enabled)
                Toggle("Open at login", isOn: Binding(
                    get: { loginOn },
                    set: { on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { NSAlert(error: error).runModal() }
                        loginOn = SMAppService.mainApp.status == .enabled
                    }))
                if !trusted {
                    HStack {
                        Label("Needs Accessibility permission", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }

            Section("Edges") {
                TrackpadDiagram(s: s)
                picker("Left edge", $s.leftAction)
                picker("Right edge", $s.rightAction)
                picker("Top edge", $s.topAction)
                picker("Bottom edge", $s.bottomAction)
            }

            Section("Top-right corner") {
                Toggle("Double-tap the corner", isOn: $s.cornerEnabled)
                Picker("Action", selection: $s.cornerAction) {
                    ForEach(CornerAction.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!s.cornerEnabled)
            }

            Section("Feel") {
                LabeledContent("Sensitivity") {
                    HStack {
                        Text("Slow").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $s.sensitivity, in: 0.5...2.0)
                        Text("Fast").font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Edge width") {
                    HStack {
                        Text("Thin").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $s.edgeWidth, in: 0.03...0.12)
                        Text("Wide").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Tick under your finger", isOn: $s.ticks)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset to defaults") { s.reset() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 720)
        .onReceive(timer) { _ in trusted = AXIsProcessTrusted() }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow?
    private let enabledItem = NSMenuItem(title: "Sazo is on", action: #selector(toggleEnabled), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.dashed", accessibilityDescription: "Sazo")
        let menu = NSMenu()
        menu.delegate = self
        enabledItem.target = self
        menu.addItem(enabledItem)
        let open = NSMenuItem(title: "Open Sazo…", action: #selector(showSettings), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sazo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if rim_start_touches(touchCallback) <= 0 {
            let alert = NSAlert()
            alert.messageText = "No trackpad found"
            alert.informativeText = "Sazo couldn't read a trackpad on this Mac."
            alert.runModal()
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        showSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    // Closing the window keeps Sazo working in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func menuNeedsUpdate(_ menu: NSMenu) {
        enabledItem.state = Settings.shared.enabled ? .on : .off
    }

    @objc func showSettings() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Sazo"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleEnabled() { Settings.shared.enabled.toggle() }

    @objc private func didWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { _ = rim_restart_touches() }
    }

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Sazo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sazo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Sazo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
