import SwiftUI

@main
struct PredatorControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuIcon") private var showMenuIcon = true

    var body: some Scene {
        MenuBarExtra(isInserted: $showMenuIcon) {
            MenuContent().environmentObject(delegate.controller)
        } label: {
            MenuLabel().environmentObject(delegate.controller)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuLabel: View {
    @EnvironmentObject var c: Controller
    var body: some View {
        Image(nsImage: MenuIcon.make(c.iconColors, text: c.showTemp ? c.cpuTemp.map { "\($0)°" } ?? "–" : nil))
            .accessibilityLabel(Text("PredatorControl"))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Created here (not as a SwiftUI StateObject) so it also works when the menu bar icon is hidden.
    let controller = Controller()

    override init() {
        super.init()
        SettingsWindowController.shared.controller = controller
    }

    /// Opening the app again (Finder, Spotlight) shows Settings: the way back if the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    /// URL scheme for Shortcuts ("Open URLs") and scripts:
    /// predatorcontrol://profile/<name>, predatorcontrol://lights/on|off|<preset name>, predatorcontrol://turbo,
    /// predatorcontrol://settings
    func application(_ application: NSApplication, open urls: [URL]) {
        let c = controller
        for url in urls where url.scheme == "predatorcontrol" {
            let arg = (url.pathComponents.dropFirst().joined(separator: "/").removingPercentEncoding ?? "")
            switch url.host?.lowercased() {
            case "profile":
                if let p = c.perfProfiles.first(where: { $0.displayName.caseInsensitiveCompare(arg) == .orderedSame
                    || $0.name.caseInsensitiveCompare(arg) == .orderedSame || $0.id.uuidString == arg }) { c.select(p.id) }
            case "lights":
                switch arg.lowercased() {
                case "on": c.lightsOn = true
                case "off": c.lightsOn = false
                default: if let p = c.presets.first(where: { $0.name.caseInsensitiveCompare(arg) == .orderedSame }) { c.load(p) }
                }
            case "turbo": c.turboPressed()   // same as pressing the turbo key
            case "settings": SettingsWindowController.shared.show()
            default: break
            }
        }
    }
}

/// The menu bar menu: readings, profiles, lighting, settings and quit.
struct MenuContent: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        Text(c.readingsLine)
        if c.safetyActive { Text("CPU too hot: fans at maximum") }
        if let e = c.lastError { Text(e) }
        Divider()
        Picker("Performance", selection: Binding(get: { c.activeProfileID }, set: { c.select($0) })) {
            ForEach(c.perfProfiles) { p in Label(p.displayName, systemImage: p.symbol).tag(p.id) }
        }
        .pickerStyle(.inline)
        if let rule = c.appOverride { Text("Chosen because \(rule.name) is open") }
        Divider()
        Toggle("Keyboard Lighting", isOn: Binding(get: { c.lightsOn }, set: { c.lightsOn = $0 }))
        Menu("Lighting Presets") {
            if c.presets.isEmpty { Text("No presets yet") }
            ForEach(c.presets) { p in Button(p.name) { c.load(p) } }
            Divider()
            Button("Edit Lighting…") { SettingsWindowController.shared.show(.lighting) }
        }
        Divider()
        Button("Settings…") { SettingsWindowController.shared.show() }.keyboardShortcut(",")
        Divider()
        Button("Quit PredatorControl") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}

/// Menu bar icon: the logo as a glyph — thin keycap outline with a large sparkle filling it,
/// optionally followed by the CPU temperature. Monochrome template unless live colors are shown.
enum MenuIcon {
    static func make(_ colors: [RGB], text: String? = nil) -> NSImage {
        let live = colors.count == 4
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = text.map { ($0 as NSString).size(withAttributes: attrs) } ?? .zero
        let size = NSSize(width: 17 + (text == nil ? 0 : ceil(textSize.width) + 3), height: 16)
        let img = NSImage(size: size, flipped: false) { _ in
            let key = NSRect(x: 1.5, y: 1.5, width: 14, height: 13)
            if live {
                NSGraphicsContext.saveGraphicsState()
                let ring = NSBezierPath(roundedRect: key.insetBy(dx: -0.65, dy: -0.65), xRadius: 4, yRadius: 4)
                ring.append(NSBezierPath(roundedRect: key.insetBy(dx: 0.65, dy: 0.65), xRadius: 3, yRadius: 3).reversed)
                ring.addClip()
                for i in 0..<4 {
                    colors[i].nsColor.setFill()
                    NSRect(x: CGFloat(i) * 17 / 4, y: 0, width: 17 / 4 + 0.5, height: size.height).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            } else {
                let outline = NSBezierPath(roundedRect: key, xRadius: 3.5, yRadius: 3.5)
                outline.lineWidth = 1.3
                NSColor.black.setStroke(); outline.stroke()
            }
            // big 4-point sparkle, concave sides
            let c = NSPoint(x: key.midX, y: key.midY), r: CGFloat = 5.6
            let pts = (0..<4).map { i -> NSPoint in
                let a = CGFloat(i) * .pi / 2 + .pi / 2
                return NSPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            }
            let star = NSBezierPath()
            star.move(to: pts[0])
            for i in 1...4 {
                let p0 = pts[i - 1], p1 = pts[i % 4]
                let m = NSPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
                let cp = NSPoint(x: c.x + (m.x - c.x) * 0.28, y: c.y + (m.y - c.y) * 0.28)
                star.curve(to: p1, controlPoint1: cp, controlPoint2: cp)
            }
            star.close()
            (live ? NSColor.labelColor : NSColor.black).setFill(); star.fill()
            if let text {
                var a = attrs
                if live { a[.foregroundColor] = NSColor.labelColor }
                (text as NSString).draw(at: NSPoint(x: 20, y: (size.height - textSize.height) / 2), withAttributes: a)
            }
            return true
        }
        img.isTemplate = !live
        img.accessibilityDescription = "PredatorControl"
        return img
    }
}
