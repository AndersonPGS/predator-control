import Foundation
import AppKit
import UserNotifications

/// Performance profiles, fan control, sensors, turbo key and temperature alert.
extension Controller {
    static let safetyOn = 95, safetyOff = 85

    var activeProfile: PerfProfile {
        perfProfiles.first { $0.id == activeProfileID } ?? PerfProfile.builtins[1]
    }

    func profile(_ id: UUID?) -> PerfProfile? { id.flatMap { id in perfProfiles.first { $0.id == id } } }

    /// User's choice (menu, settings, turbo key, URL). Overrides a running app rule until that app quits.
    func select(_ id: UUID) {
        guard perfProfiles.contains(where: { $0.id == id }) else { return }
        if let rule = appOverride { suppressedRuleBundle = rule.bundleID; appOverride = nil }
        baseProfileID = id
        activeProfileID = id
    }

    func profilesChanged(_ old: [PerfProfile]) {
        saveJSON(perfProfiles, "perfProfiles")
        let before = old.first { $0.id == activeProfileID }
        if !perfProfiles.contains(where: { $0.id == activeProfileID }) {
            select(PerfProfile.balancedID)
        } else if before?.fanMode != activeProfile.fanMode || before?.fixedPercent != activeProfile.fixedPercent
                    || before?.curve != activeProfile.curve {
            applyProfile(lighting: false)
        }
        if !perfProfiles.contains(where: { $0.id == turboTarget }) { turboTarget = PerfProfile.turboID }
    }

    func profileActivated() {
        applyProfile()
    }

    /// Sends the active profile to the hardware.
    func applyProfile(lighting: Bool = true) {
        let p = activeProfile
        fanPercent = nil; smoothedTemp = nil; lowerStreak = 0; resendCount = 0
        safetyActive = false
        do {
            switch p.fanMode {
            case .auto: try kb.setFans(max: false); try kb.setTurboLED(false)
            case .max: try kb.setFans(max: true); try kb.setTurboLED(true)
            case .fixed, .curve:
                try kb.setTurboLED(false)
                if customFansSupported == false || !driverSupportsCustomFans { try kb.setFans(max: false) } else { readSensors() }
            }
            lastError = nil
        } catch { lastError = error.localizedDescription }
        if lighting, let id = p.lightPreset, let preset = presets.first(where: { $0.id == id }) { load(preset) }
        updateSensorRate()
    }

    // MARK: sensors

    /// Polls every 2 s when something needs live values (custom fans, settings open, temperature in the
    /// menu bar, alerts); otherwise every 10 s, just enough for the menu and history.
    func updateSensorRate() {
        let fast = activeProfile.fanMode.isCustom || sensorViewers > 0 || showTemp || tempAlert
        let interval: TimeInterval = fast ? 2 : 10
        guard interval != sensorInterval || sensorTimer == nil else { return }
        sensorInterval = interval
        sensorTimer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readSensors() }
        }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        sensorTimer = t
        readSensors()
    }

    func readSensors() {
        guard driverConnected else { return }
        cpuRPM = try? kb.fanRPM(cpu: true)
        gpuRPM = try? kb.fanRPM(cpu: false)
        cpuTemp = try? kb.temperature(sensor: 0x01)
        sysTemp = try? kb.temperature(sensor: 0x03)
        if history.last.map({ Date().timeIntervalSince($0.date) >= 10 }) ?? true {
            history.append(SensorSample(date: Date(), cpuTemp: cpuTemp, cpuRPM: cpuRPM, gpuRPM: gpuRPM))
            let cutoff = Date().addingTimeInterval(-3600)
            if let first = history.firstIndex(where: { $0.date >= cutoff }), first > 0 { history.removeFirst(first) }
        }
        controlFans()
        checkTemperatureAlert()
        // While calibrating, check every minute so the charge limit comes back when it ends.
        if batteryHealth?.calibrating == true && Date().timeIntervalSince(lastBatteryCheck) >= 60 { refreshBattery() }
    }

    /// Custom profiles: follow the curve (or fixed speed) with smoothing, and force max when too hot.
    private func controlFans() {
        let p = activeProfile
        guard p.fanMode.isCustom, driverSupportsCustomFans, customFansSupported != false, let t = cpuTemp else { return }
        if t >= Self.safetyOn && !safetyActive {
            safetyActive = true
            fanPercent = nil
            try? kb.setFans(max: true)
            return
        }
        if safetyActive {
            if t >= Self.safetyOff { resendCount += 1; if resendCount % 10 == 0 { try? kb.setFans(max: true) }; return }
            safetyActive = false
        }
        // Rise immediately; drop only after 3 lower readings in a row (avoids the fans hunting).
        smoothedTemp = smoothedTemp.map { $0 * 0.6 + Double(t) * 0.4 } ?? Double(t)
        let target = p.fanMode == .fixed ? p.fixedPercent : p.percent(at: smoothedTemp ?? Double(t))
        var send = target
        if let cur = fanPercent, target < cur {
            lowerStreak += 1
            if lowerStreak < 3 { send = cur }
        } else { lowerStreak = 0 }
        resendCount += 1
        // Re-send periodically in case the firmware (or the driver's watchdog after sleep) changed the mode.
        guard send != fanPercent || resendCount >= 15 else { return }
        resendCount = 0
        do {
            try kb.setFansCustom(cpu: send, gpu: send)
            fanPercent = send
            customFansSupported = true
        } catch {
            customFansSupported = false
            fanPercent = nil
            try? kb.setFans(max: false)
            lastError = NSLocalizedString("This laptop's firmware rejected custom fan speeds. Using automatic.", comment: "")
        }
    }

    var readingsLine: String {
        guard driverConnected else { return NSLocalizedString("Driver not loaded", comment: "") }
        let temp = cpuTemp.map { String(format: NSLocalizedString("CPU %d °C", comment: ""), $0) } ?? "CPU —"
        let fans = String(format: NSLocalizedString("Fans %@ / %@ RPM", comment: ""),
                          cpuRPM.map(String.init) ?? "—", gpuRPM.map(String.init) ?? "—")
        return "\(temp)  ·  \(fans)"
    }

    // MARK: turbo key

    func startTurboKey() {
        kb.startEvents { [weak self] function, key, _ in
            // Acer WMI: function 0x7 = gaming key event, key 0x4 = turbo key.
            guard function == 0x7, key == 0x4 else { return }
            MainActor.assumeIsolated { self?.turboPressed() }
        }
    }

    func turboPressed() {
        switch turboAction {
        case .nothing: return
        case .toggle:
            if activeProfileID == turboTarget {
                select(previousProfileID.flatMap { profile($0)?.id } ?? PerfProfile.balancedID)
            } else {
                previousProfileID = activeProfileID
                select(turboTarget)
            }
        case .cycle:
            let i = perfProfiles.firstIndex { $0.id == activeProfileID } ?? 0
            select(perfProfiles[(i + 1) % perfProfiles.count].id)
        }
        if showHUD { HUD.shared.show(symbol: activeProfile.symbol, text: activeProfile.displayName) }
    }

    // MARK: profiles editing

    func addProfile() -> UUID {
        var p = PerfProfile(name: uniqueName(NSLocalizedString("Custom", comment: "new profile name")),
                            symbol: "slider.horizontal.3", fanMode: .curve)
        p.curve = [25, 30, 40, 55, 75, 100]
        perfProfiles.append(p)
        return p.id
    }

    func duplicate(_ p: PerfProfile) -> UUID {
        var n = p
        n.id = UUID()
        n.name = uniqueName(p.displayName)
        if p.isBuiltin { n.symbol = "slider.horizontal.3" }
        perfProfiles.append(n)
        return n.id
    }

    func remove(_ id: UUID) {
        guard let p = profile(id), !p.isBuiltin else { return }
        perfProfiles.removeAll { $0.id == id }
        appRules.removeAll { $0.profile == id }
        if profileOnAC == id { profileOnAC = nil }
        if profileOnBattery == id { profileOnBattery = nil }
    }

    private func uniqueName(_ base: String) -> String {
        let names = Set(perfProfiles.map(\.displayName))
        if !names.contains(base) { return base }
        var i = 2
        while names.contains("\(base) \(i)") { i += 1 }
        return "\(base) \(i)"
    }

    // MARK: temperature alert

    func tempAlertChanged() {
        updateSensorRate()
        guard tempAlert else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.notificationsDenied = !granted } }
        }
    }

    private func checkTemperatureAlert() {
        guard tempAlert, let t = cpuTemp else { return }
        if t >= Self.safetyOn {
            let since = hotSince ?? Date()
            hotSince = since
            guard !alerted, Date().timeIntervalSince(since) >= 60 else { return }
            alerted = true
            let content = UNMutableNotificationContent()
            content.title = NSLocalizedString("CPU is very hot", comment: "")
            content.body = String(format: NSLocalizedString("The CPU has been at %d °C for over a minute. Check the air vents and what is running.", comment: ""), t)
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "hot", content: content, trigger: nil))
        } else if t < Self.safetyOff {
            hotSince = nil
            alerted = false
        }
    }
}
