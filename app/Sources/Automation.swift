import Foundation
import AppKit
import UserNotifications
import IOKit.ps
import IOKit.kext

/// Automations: profile by power source and by running app, lights off when idle or with the display.
extension Controller {
    func startAutomations() {
        onBattery = Self.isOnBattery()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let c = Unmanaged<Controller>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { c.powerChanged() }
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
        // Apply the rule for the current power source at launch.
        if let id = onBattery ? profileOnBattery : profileOnAC, profile(id) != nil { baseProfileID = id; activeProfileID = id }

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateAppRules() }
            }
        }
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.lightsOffWithDisplay == true { self?.suppressReasons.insert("display") } }
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.suppressReasons.remove("display") }
        }
        evaluateAppRules()
        updateIdleTimer()
    }

    static func isOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }

    func powerChanged() {
        let now = Self.isOnBattery()
        refreshBattery()
        guard now != onBattery else { return }
        onBattery = now
        if dimOnBattery { apply() }
        if let id = now ? profileOnBattery : profileOnAC, profile(id) != nil {
            baseProfileID = id
            if appOverride == nil { activeProfileID = id }
        }
    }

    /// While an app with a rule is open, use its profile; when it quits, go back to the previous one.
    func evaluateAppRules() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if let b = suppressedRuleBundle, !running.contains(b) { suppressedRuleBundle = nil }
        let rule = appRules.first { running.contains($0.bundleID) && $0.bundleID != suppressedRuleBundle && profile($0.profile) != nil }
        if let rule {
            guard appOverride?.id != rule.id || activeProfileID != rule.profile else { return }
            appOverride = rule
            activeProfileID = rule.profile
        } else if appOverride != nil {
            appOverride = nil
            activeProfileID = baseProfileID
        }
    }

    func addAppRule(url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, !appRules.contains(where: { $0.bundleID == id }) else { return }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        appRules.append(AppRule(bundleID: id, name: name, path: url.path, profile: PerfProfile.turboID))
    }

    // MARK: idle

    func updateIdleTimer() {
        idleTimer?.invalidate(); idleTimer = nil
        guard idleOffMinutes > 0 else { suppressReasons.remove("idle"); return }
        // Check every 5 s; every second while the lights are off so they come back right away.
        let interval: TimeInterval = suppressReasons.contains("idle") ? 1 : 5
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIdle() }
        }
        t.tolerance = interval * 0.3
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }

    private func checkIdle() {
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
        let wasIdle = suppressReasons.contains("idle")
        let isIdle = idle >= Double(idleOffMinutes * 60)
        guard isIdle != wasIdle else { return }
        if isIdle { suppressReasons.insert("idle") } else { suppressReasons.remove("idle") }
        updateIdleTimer()
    }
}

// MARK: battery

struct BatteryInfo {
    var percent: Int?
    var maxCapacity: Int?
    var designCapacity: Int?
    var cycles: Int?
    var temperature: Double?
    var charging: Bool
    var external: Bool
    var fullyCharged = false
    var health: Int? {
        guard let m = maxCapacity, let d = designCapacity, d > 0 else { return nil }
        return min(100, Int((Double(m) / Double(d) * 100).rounded()))
    }
}

extension Controller {
    func refreshBattery() {
        let wasCalibrating = batteryHealth?.calibrating == true
        batteryHealth = try? kb.batteryHealth()
        batteryInfo = Self.readBatteryInfo()
        lastBatteryCheck = Date()
        // Calibration turns the charge limit off; turn it back on when calibration ends.
        if wasCalibrating && batteryHealth?.calibrating == false { restoreChargeLimit() }
        if batteryHealth?.calibrating == true { followCalibration() }
    }

    /// The firmware runs the battery down and charges it back, but keeps reporting "calibrating"
    /// afterwards (Acer Care Center stops it on Windows). Stop it once the battery went low and is full again.
    private func followCalibration() {
        guard let b = batteryInfo, let pct = b.percent else { return }
        if pct <= 15 && !calibrationReachedLow { calibrationReachedLow = true }
        guard calibrationReachedLow, pct >= 100, b.fullyCharged || !b.charging else { return }
        calibrationReachedLow = false
        setCalibration(false)
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Battery calibration finished", comment: "")
        content.body = NSLocalizedString("The battery was run down and fully charged again. You can use it normally.", comment: "")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "calibration", content: content, trigger: nil))
    }

    /// Saved so a restart of the app in the middle of a calibration doesn't lose the phase.
    var calibrationReachedLow: Bool {
        get { defaults.bool(forKey: "calibrationReachedLow") }
        set { defaults.set(newValue, forKey: "calibrationReachedLow"); objectWillChange.send() }
    }

    static func readBatteryInfo() -> BatteryInfo? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }
        let maxCap = d["AppleRawMaxCapacity"] as? Int ?? d["MaxCapacity"] as? Int
        let cur = d["AppleRawCurrentCapacity"] as? Int ?? d["CurrentCapacity"] as? Int
        var percent: Int?
        if let c = cur, let m = maxCap, m > 0 { percent = min(100, Int((Double(c) / Double(m) * 100).rounded())) }
        let cycles = d["CycleCount"] as? Int
        return BatteryInfo(percent: percent, maxCapacity: maxCap, designCapacity: d["DesignCapacity"] as? Int,
                           cycles: cycles, temperature: (d["Temperature"] as? Int).map { Double($0) / 100 },
                           charging: d["IsCharging"] as? Bool ?? false, external: d["ExternalConnected"] as? Bool ?? false,
                           fullyCharged: d["FullyCharged"] as? Bool ?? false)
    }

    func setChargeLimit(_ on: Bool) {
        do {
            try kb.setChargeLimit(on)
            defaults.set(on, forKey: "chargeLimit")
            lastError = nil
        } catch { lastError = error.localizedDescription }
        refreshBattery()
    }

    func setCalibration(_ on: Bool) {
        calibrationReachedLow = false   // new calibration, or stopped by hand
        do { try kb.setCalibration(on); lastError = nil } catch { lastError = error.localizedDescription }
        refreshBattery()
    }

    /// The firmware usually keeps the setting, but re-apply it if it was lost (e.g. after a BIOS reset).
    func restoreChargeLimit() {
        guard let want = defaults.object(forKey: "chargeLimit") as? Bool, let h = batteryHealth,
              h.chargeLimitSupported, !h.calibrating, h.chargeLimitOn != want else { return }
        try? kb.setChargeLimit(want)
        refreshBattery()
    }

    /// Custom fan speeds and battery health came with driver 1.3.
    var driverSupportsCustomFans: Bool {
        guard let v = driverVersion else { return false }
        return v.compare("1.3", options: .numeric) != .orderedAscending
    }

    static func loadedDriverVersion() -> String? {
        let id = "com.predatorcontrol.PredatorWMI" as CFString
        guard let info = KextManagerCopyLoadedKextInfo([id] as CFArray, ["CFBundleVersion"] as CFArray)?
                .takeRetainedValue() as? [String: Any],
              let k = info[id as String] as? [String: Any] else { return nil }
        return k["CFBundleVersion"] as? String
    }
}
