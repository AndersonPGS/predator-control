import AppKit
import SwiftUI

enum SettingsPane: Int, CaseIterable {
    case general, lighting, performance, automations, battery, about

    var title: String {
        switch self {
        case .general: return NSLocalizedString("General", comment: "settings pane")
        case .lighting: return NSLocalizedString("Lighting", comment: "settings pane")
        case .performance: return NSLocalizedString("Performance", comment: "settings pane")
        case .automations: return NSLocalizedString("Automations", comment: "settings pane")
        case .battery: return NSLocalizedString("Battery", comment: "settings pane")
        case .about: return NSLocalizedString("About", comment: "settings pane")
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .lighting: return "keyboard"
        case .performance: return "fan"
        case .automations: return "wand.and.stars"
        case .battery: return "battery.75percent"
        case .about: return "info.circle"
        }
    }
    var height: CGFloat {
        switch self {
        case .general: return 470
        case .lighting: return 600
        case .performance: return 720
        case .automations: return 520
        case .battery: return 520
        case .about: return 400
        }
    }
}

/// Settings window with toolbar panes (as in System Settings-era apps): the title follows the pane,
/// the last pane is restored, minimize and zoom are unavailable, and changes apply immediately.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private var tabs: SettingsTabs?
    weak var controller: Controller?

    func show(_ pane: SettingsPane? = nil) {
        guard let controller else { return }
        if window == nil {
            let tabs = SettingsTabs()
            tabs.tabStyle = .toolbar
            tabs.transitionOptions = []
            for p in SettingsPane.allCases {
                let host = NSHostingController(rootView: SettingsPaneView(pane: p).environmentObject(controller))
                host.title = p.title
                let item = NSTabViewItem(viewController: host)
                item.label = p.title
                item.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: p.title)
                tabs.addTabViewItem(item)
            }
            let w = SettingsNSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
            self.tabs = tabs
            let saved = SettingsPane(rawValue: UserDefaults.standard.integer(forKey: "settingsPane")) ?? .general
            tabs.selectedTabViewItemIndex = saved.rawValue
            tabs.resizeWindow(for: saved, animate: false)
            w.center()
            w.setFrameAutosaveName("PredatorControlSettings")
            tabs.resizeWindow(for: saved, animate: false)
        }
        if let pane, let tabs { tabs.selectedTabViewItemIndex = pane.rawValue }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private final class SettingsTabs: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard let item, let pane = SettingsPane(rawValue: tabView.indexOfTabViewItem(item)) else { return }
        UserDefaults.standard.set(pane.rawValue, forKey: "settingsPane")
        resizeWindow(for: pane, animate: view.window?.isVisible == true)
    }

    /// Each pane has its own height; keep the window's top edge in place.
    func resizeWindow(for pane: SettingsPane, animate: Bool) {
        guard let w = view.window else { return }
        let content = NSRect(x: 0, y: 0, width: 600, height: pane.height)
        var frame = w.frameRect(forContentRect: content)
        frame.origin.x = w.frame.minX
        frame.origin.y = w.frame.maxY - frame.height
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        w.setFrame(frame, display: true, animate: animate && !reduceMotion)
    }
}

/// Closes with ⌘W even though the app has no visible main menu.
private final class SettingsNSWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil); return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct SettingsPaneView: View {
    let pane: SettingsPane
    var body: some View {
        Group {
            switch pane {
            case .general: GeneralPane()
            case .lighting: LightingPane()
            case .performance: PerformancePane()
            case .automations: AutomationsPane()
            case .battery: BatteryPane()
            case .about: AboutPane()
            }
        }
        .formStyle(.grouped)
        .frame(width: 600, height: pane.height)
    }
}

// MARK: General

struct GeneralPane: View {
    @EnvironmentObject var c: Controller
    @AppStorage("showMenuIcon") private var showMenuIcon = true

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
            }
            Section("Menu bar") {
                Toggle("Show icon in menu bar", isOn: $showMenuIcon)
                if !showMenuIcon {
                    Text("To open these settings again, open PredatorControl from the Applications folder.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Toggle("Show keyboard colors in the icon", isOn: $c.liveIcon).disabled(!showMenuIcon)
                Toggle("Show CPU temperature", isOn: $c.showTemp).disabled(!showMenuIcon)
            }
            Section {
                Picker("When pressed", selection: $c.turboAction) {
                    ForEach(TurboAction.allCases) { Text($0.title).tag($0) }
                }
                if c.turboAction == .toggle {
                    Picker("Profile", selection: $c.turboTarget) {
                        ForEach(c.perfProfiles) { Text($0.displayName).tag($0.id) }
                    }
                }
                Toggle("Show the profile name on screen", isOn: $c.showHUD).disabled(c.turboAction == .nothing)
            } header: {
                Text("Turbo key")
            } footer: {
                Text("Pressing it again returns to the previous profile.")
                    .font(.callout).foregroundStyle(.secondary).opacity(c.turboAction == .toggle ? 1 : 0)
            }
            Section {
                Toggle("Alert when the CPU stays very hot", isOn: $c.tempAlert)
                if c.tempAlert && c.notificationsDenied {
                    Label("Notifications are turned off for PredatorControl in System Settings > Notifications.",
                          systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("You get a notification if the CPU stays at 95 °C or more for over a minute.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Automations

struct AutomationsPane: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        Form {
            Section {
                Picker("On battery", selection: $c.profileOnBattery) { profileOptions }
                Picker("On power adapter", selection: $c.profileOnAC) { profileOptions }
                Toggle("Dim keyboard lighting on battery", isOn: $c.dimOnBattery)
            } header: {
                Text("Power source")
            } footer: {
                Text("Applied when you plug in or unplug the power adapter.").font(.callout).foregroundStyle(.secondary)
            }
            Section {
                ForEach($c.appRules) { $rule in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: rule.path)).resizable().frame(width: 20, height: 20)
                        Text(rule.name)
                        Spacer()
                        Picker(rule.name, selection: $rule.profile) {
                            ForEach(c.perfProfiles) { Text($0.displayName).tag($0.id) }
                        }
                        .labelsHidden().fixedSize()
                        Button { c.appRules.removeAll { $0.id == rule.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Remove \(rule.name)"))
                    }
                }
                Button("Add App…", action: chooseApp)
            } header: {
                Text("Apps")
            } footer: {
                Text("While one of these apps is open, its profile is used. When it quits, the previous profile returns.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Keyboard lighting") {
                Picker("Turn off when idle", selection: $c.idleOffMinutes) {
                    Text("Never").tag(0)
                    ForEach([1, 2, 5, 10, 15, 30], id: \.self) { Text("After \($0) min").tag($0) }
                }
                Toggle("Turn off when the display sleeps", isOn: $c.lightsOffWithDisplay)
            }
        }
    }

    @ViewBuilder private var profileOptions: some View {
        Text("Don't change").tag(UUID?.none)
        ForEach(c.perfProfiles) { Text($0.displayName).tag(Optional($0.id)) }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = NSLocalizedString("Add", comment: "")
        if panel.runModal() == .OK { panel.urls.forEach(c.addAppRule) }
    }
}

// MARK: Battery

struct BatteryPane: View {
    @EnvironmentObject var c: Controller
    @State private var confirmCalibration = false
    private let refresh = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if let h = c.batteryHealth {
                Section {
                    Toggle("Limit charging to 80%", isOn: Binding(get: { h.chargeLimitOn }, set: { c.setChargeLimit($0) }))
                        .disabled(!h.chargeLimitSupported || h.calibrating)
                } header: {
                    Text("Battery health")
                } footer: {
                    Text("Keeping the battery at 100% while plugged in wears it out faster. With this on, charging stops at 80% and the laptop runs on the power adapter. Turn it off before a trip to get a full charge.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section {
                    if h.calibrating {
                        HStack {
                            ProgressView().controlSize(.small)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.calibrationReachedLow ? "Calibrating: charging back to 100%…"
                                     : "Calibrating: running the battery down…")
                                Text("Keep the power adapter connected. It stops by itself at the end.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Stop") { c.setCalibration(false) }
                        }
                    } else {
                        Button("Calibrate Battery…") { confirmCalibration = true }
                            .disabled(!h.calibrationSupported || c.onBattery)
                        if c.onBattery {
                            Text("Connect the power adapter to calibrate.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Calibration")
                } footer: {
                    Text("Calibration fully charges and discharges the battery so the charge shown is accurate again. It takes a few hours. Do it only if the percentage seems wrong.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Section("Battery health") {
                    Label(c.driverConnected
                          ? "This needs driver 1.3 or later. Restart the Mac to finish installing it."
                          : "The PredatorWMI driver is not loaded.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            if let b = c.batteryInfo {
                Section("Status") {
                    LabeledContent("Charge", value: b.percent.map { "\($0)%" } ?? "—")
                    LabeledContent("Power source", value: c.onBattery ? String(localized: "Battery")
                                   : String(localized: b.charging ? "Power adapter, charging" : "Power adapter"))
                    if let health = b.health, let m = b.maxCapacity, let d = b.designCapacity {
                        LabeledContent("Maximum capacity", value: "\(health)%  (\(m) / \(d) mAh)")
                    }
                    if let cy = b.cycles, cy > 0 { LabeledContent("Cycle count", value: "\(cy)") }
                    if let t = b.temperature, t > 0 { LabeledContent("Temperature", value: String(format: "%.0f °C", t)) }
                }
            }
        }
        .onAppear { c.refreshBattery() }
        .onReceive(refresh) { _ in c.refreshBattery() }
        .confirmationDialog("Calibrate the battery?", isPresented: $confirmCalibration) {
            Button("Start Calibration") { c.setCalibration(true) }
        } message: {
            Text("Keep the power adapter connected the whole time. The battery will charge to 100%, run down and charge again, which takes a few hours. You can keep using the Mac.")
        }
    }
}

// MARK: About

struct AboutPane: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PredatorControl").font(.title2.weight(.semibold))
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
                            .foregroundStyle(.secondary)
                        Text("Keyboard lighting, fans and battery for the Acer Predator Helios 300 on macOS.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section("Driver") {
                LabeledContent("PredatorWMI", value: c.driverVersion ?? String(localized: "Not loaded"))
                LabeledContent("Custom fan speeds", value: c.customFansSupported == nil ? String(localized: "Not tested yet")
                               : String(localized: c.customFansSupported! ? "Supported" : "Not supported"))
                LabeledContent("Battery health", value: c.batteryHealth == nil ? String(localized: "Unavailable")
                               : String(localized: "Supported"))
            }
            Section {
                Link("Project page on GitHub", destination: URL(string: "https://github.com/AndersonPGS/predator-control")!)
                Text("Built on the reverse engineering of the acer-wmi Linux driver and the facer project. GPL-3.0 license.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
