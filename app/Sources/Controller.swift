import Foundation
import SwiftUI
import AppKit
import ServiceManagement

/// App state and hardware control. Lighting lives here; fans, automations and battery are in extensions.
@MainActor
final class Controller: ObservableObject {
    let kb = Keyboard()
    let defaults = UserDefaults.standard

    // MARK: lighting state
    @Published var state: LightState { didSet { if state != oldValue { saveJSON(state, "state"); scheduleApply() } } }
    @Published var presets: [LightPreset] { didSet { saveJSON(presets, "profiles") } }
    /// Last lighting before the user turned the lights off from the menu.
    var stateBeforeOff: LightState?
    @Published var lastError: String?
    /// Approximate colors currently on the keyboard (preview and live icon).
    @Published var preview: [RGB] = []
    /// Colors drawn in the menu bar icon. Empty = monochrome outline.
    @Published var iconColors: [RGB] = []
    /// Lighting settings pane is visible: keep the preview animated.
    var previewLive = false
    /// Reasons the lights are temporarily off (idle, display asleep).
    var suppressReasons: Set<String> = [] { didSet { if suppressReasons.isEmpty != oldValue.isEmpty { apply() } } }

    var pending: DispatchWorkItem?
    var animTimer: Timer?
    let animator = Animator()
    var animStart = Date()
    var frameCount = 0
    var lastSent: [RGB] = []
    var audioTap: AnyObject?

    // MARK: performance state
    @Published var perfProfiles: [PerfProfile] { didSet { profilesChanged(oldValue) } }
    @Published var activeProfileID: UUID { didSet { if activeProfileID != oldValue { profileActivated() } } }
    /// Profile chosen by the user or a power-source rule (an app rule may temporarily override it).
    var baseProfileID: UUID { didSet { defaults.set(baseProfileID.uuidString, forKey: "baseProfile") } }
    var appOverride: AppRule?
    var suppressedRuleBundle: String?
    var previousProfileID: UUID?
    @Published var cpuRPM: Int?
    @Published var gpuRPM: Int?
    @Published var cpuTemp: Int?
    @Published var sysTemp: Int?
    /// Percent last sent in custom fan mode (nil = not in custom mode).
    @Published var fanPercent: Int?
    /// CPU too hot: fans forced to maximum until it cools down.
    @Published var safetyActive = false
    @Published var history: [SensorSample] = []
    /// nil = not tried yet; false = firmware rejected custom fan speeds.
    @Published var customFansSupported: Bool?
    @Published var driverConnected = false
    @Published var driverVersion: String?
    var sensorTimer: Timer?
    var sensorInterval: TimeInterval = 0
    var sensorViewers = 0 { didSet { updateSensorRate() } }
    var smoothedTemp: Double?
    var lowerStreak = 0
    var resendCount = 0
    var hotSince: Date?
    var alerted = false

    // MARK: automations
    @Published var onBattery = false
    var powerSource: CFRunLoopSource?
    var idleTimer: Timer?

    // MARK: battery
    @Published var batteryHealth: Keyboard.BatteryHealth?
    @Published var batteryInfo: BatteryInfo?
    var lastBatteryCheck = Date.distantPast

    // MARK: preferences
    @Published var liveIcon: Bool { didSet { defaults.set(liveIcon, forKey: "liveIcon"); refreshIcon() } }
    @Published var showTemp: Bool { didSet { defaults.set(showTemp, forKey: "showTemp"); updateSensorRate() } }
    @Published var showHUD: Bool { didSet { defaults.set(showHUD, forKey: "showHUD") } }
    @Published var turboAction: TurboAction { didSet { defaults.set(turboAction.rawValue, forKey: "turboAction") } }
    @Published var turboTarget: UUID { didSet { defaults.set(turboTarget.uuidString, forKey: "turboTarget") } }
    @Published var tempAlert: Bool { didSet { defaults.set(tempAlert, forKey: "tempAlert"); tempAlertChanged() } }
    @Published var notificationsDenied = false
    @Published var profileOnBattery: UUID? { didSet { defaults.set(profileOnBattery?.uuidString, forKey: "profileOnBattery") } }
    @Published var profileOnAC: UUID? { didSet { defaults.set(profileOnAC?.uuidString, forKey: "profileOnAC") } }
    @Published var dimOnBattery: Bool { didSet { defaults.set(dimOnBattery, forKey: "dimOnBattery"); if onBattery { apply() } } }
    @Published var appRules: [AppRule] { didSet { saveJSON(appRules, "appRules"); evaluateAppRules() } }
    @Published var idleOffMinutes: Int { didSet { defaults.set(idleOffMinutes, forKey: "idleOffMinutes"); updateIdleTimer() } }
    @Published var lightsOffWithDisplay: Bool { didSet { defaults.set(lightsOffWithDisplay, forKey: "lightsOffWithDisplay") } }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    init() {
        let d = UserDefaults.standard
        // Migrate settings from PredatorRGB (previous name of the app).
        if d.data(forKey: "state") == nil, let old = UserDefaults(suiteName: "com.predatorrgb.app") {
            for key in ["state", "profiles", "liveIcon"] { if let v = old.object(forKey: key) { d.set(v, forKey: key) } }
        }
        func load<T: Decodable>(_ key: String) -> T? { d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        func uuid(_ key: String) -> UUID? { d.string(forKey: key).flatMap(UUID.init) }
        func bool(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) as? Bool ?? def }

        state = load("state") ?? LightState()
        presets = load("profiles") ?? []
        var profiles: [PerfProfile] = load("perfProfiles") ?? []
        for b in PerfProfile.builtins.reversed() where !profiles.contains(where: { $0.id == b.id }) { profiles.insert(b, at: 0) }
        perfProfiles = profiles
        let base = uuid("baseProfile").flatMap { id in profiles.contains { $0.id == id } ? id : nil } ?? PerfProfile.balancedID
        baseProfileID = base
        activeProfileID = base
        liveIcon = bool("liveIcon", false)
        showTemp = bool("showTemp", false)
        showHUD = bool("showHUD", true)
        turboAction = d.string(forKey: "turboAction").flatMap(TurboAction.init) ?? .toggle
        turboTarget = uuid("turboTarget") ?? PerfProfile.turboID
        tempAlert = bool("tempAlert", false)
        profileOnBattery = uuid("profileOnBattery")
        profileOnAC = uuid("profileOnAC")
        dimOnBattery = bool("dimOnBattery", false)
        appRules = load("appRules") ?? []
        idleOffMinutes = d.integer(forKey: "idleOffMinutes")
        lightsOffWithDisplay = bool("lightsOffWithDisplay", true)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { self?.apply(); self?.applyProfile() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willTerminate() }
        }
        startAutomations()
        connectWithRetry(attempts: 10)
    }

    /// The driver may load a few seconds after login: retry until it answers.
    private func connectWithRetry(attempts: Int) {
        do { try kb.connect() } catch {
            driverConnected = false
            lastError = error.localizedDescription
            if attempts > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    MainActor.assumeIsolated { self?.connectWithRetry(attempts: attempts - 1) }
                }
            }
            return
        }
        driverConnected = true
        driverVersion = Self.loadedDriverVersion()
        lastError = nil
        apply()
        applyProfile()
        startTurboKey()
        refreshBattery()
        restoreChargeLimit()
    }

    private func willSleep() {
        stopAnimation()
        if #available(macOS 14.2, *), let tap = audioTap as? AudioTap { tap.stop() }
        audioTap = nil
    }

    private func willTerminate() {
        // Never leave the fans at max or in custom mode after the app quits.
        if activeProfile.fanMode != .auto || safetyActive {
            try? kb.setFans(max: false); try? kb.setTurboLED(false)
        }
    }

    func saveJSON<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { defaults.set(data, forKey: key) }
    }

    // MARK: lighting

    private var audioBands: [Float] {
        if #available(macOS 14.2, *), let tap = audioTap as? AudioTap { return tap.bands() }
        return [0, 0, 0, 0]
    }

    /// Starts system-audio capture only for music effects (permission is requested on first use).
    private func updateAudio(_ want: Bool) {
        guard #available(macOS 14.2, *) else { return }
        if want {
            let tap = (audioTap as? AudioTap) ?? AudioTap()
            audioTap = tap
            do { try tap.start() } catch { lastError = error.localizedDescription }
        } else if let tap = audioTap as? AudioTap {
            tap.stop(); audioTap = nil
        }
    }

    private func scheduleApply() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.apply() } }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    func stopAnimation() { animTimer?.invalidate(); animTimer = nil }

    /// Brightness actually sent: halved on battery when "dim on battery" is on.
    var effectiveBrightness: Int { onBattery && dimOnBattery ? state.brightness / 2 : state.brightness }

    private func startAnimation() throws {
        stopAnimation()
        let first = animator.frame(state.softEffect, t: 0, speed: state.speed, palette: state.palette)
        try kb.setStatic(first, brightness: effectiveBrightness)
        lastSent = first
        animStart = Date()
        let interval = state.softEffect.slow ? state.softEffect.updateInterval
            : 1.0 / (state.softEffect.isMusic ? 30.0 : Double(max(5, min(state.fps, 30))))
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval * 0.2   // lets macOS batch wakeups
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func tick() {
        let t = Date().timeIntervalSince(animStart)
        let colors = animator.frame(state.softEffect, t: t, speed: state.speed, palette: state.palette, audio: audioBands)
        // Only send zones that changed: fewer ACPI/EC calls.
        do {
            for z in 0..<4 where lastSent.count != 4 || colors[z] != lastSent[z] {
                try kb.setZone(z, colors[z])
            }
            lastSent = colors
        } catch { lastError = error.localizedDescription; stopAnimation(); return }
        frameCount += 1
        if previewLive { preview = colors }
        if liveIcon && (state.softEffect.slow || frameCount % 10 == 0) {
            if !previewLive { preview = colors }
            refreshIcon()
        }
    }

    func apply() {
        stopAnimation()
        let suppressed = !suppressReasons.isEmpty
        updateAudio(!suppressed && state.mode == .animated && state.softEffect.isMusic)
        do {
            if suppressed {
                try kb.off()
                preview = []
                refreshIcon()
                lastError = nil
                return
            }
            switch state.mode {
            case .animated:
                try startAnimation()
                preview = lastSent
            case .staticColor:
                let z = state.approximateColors
                try kb.setStatic(z, brightness: effectiveBrightness)
                preview = z
            case .effect:
                preview = state.approximateColors
                try kb.setEffect(state.effect, speed: state.speed, brightness: effectiveBrightness,
                                 direction: state.direction, color: state.effectColor)
            case .off:
                try kb.off()
                preview = []
            }
            refreshIcon()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Live icon: zone colors. Otherwise a monochrome icon that never changes while animating.
    func refreshIcon() {
        let target = liveIcon ? preview : []
        if target != iconColors { iconColors = target }
    }

    var lightsOn: Bool {
        get { state.mode != .off }
        set {
            if newValue {
                if let s = stateBeforeOff { state = s } else if state.mode == .off { state.mode = .staticColor }
            } else if state.mode != .off {
                stateBeforeOff = state
                state.mode = .off
            }
        }
    }

    func savePreset(named name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        if let i = presets.firstIndex(where: { $0.name == n }) { presets[i].state = state }
        else { presets.append(LightPreset(name: n, state: state)) }
    }

    func load(_ p: LightPreset) { state = p.state }

    func delete(_ p: LightPreset) {
        presets.removeAll { $0.id == p.id }
        for i in perfProfiles.indices where perfProfiles[i].lightPreset == p.id { perfProfiles[i].lightPreset = nil }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { lastError = String(format: NSLocalizedString("Launch at login: %@", comment: ""), error.localizedDescription) }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
