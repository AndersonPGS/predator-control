import Foundation

enum FanMode: String, Codable, CaseIterable, Identifiable {
    case auto, max, fixed, curve
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return NSLocalizedString("Automatic", comment: "fan mode")
        case .max: return NSLocalizedString("Maximum", comment: "fan mode")
        case .fixed: return NSLocalizedString("Fixed speed", comment: "fan mode")
        case .curve: return NSLocalizedString("Custom curve", comment: "fan mode")
        }
    }
    /// Modes where the app drives the fans itself (firmware custom mode).
    var isCustom: Bool { self == .fixed || self == .curve }
}

/// A performance profile: how the fans behave, plus an optional keyboard lighting preset.
struct PerfProfile: Codable, Identifiable, Equatable, Hashable {
    /// Temperatures (°C) of the curve points; `curve` holds the fan percent for each one.
    static let curveTemps = [40, 50, 60, 70, 80, 90]

    static let quietID = UUID(uuidString: "5A1E0D2A-0001-4000-8000-000000000001")!
    static let balancedID = UUID(uuidString: "5A1E0D2A-0002-4000-8000-000000000002")!
    static let turboID = UUID(uuidString: "5A1E0D2A-0003-4000-8000-000000000003")!

    var id = UUID()
    var name: String
    var symbol = "dial.medium"
    var fanMode: FanMode = .auto
    var fixedPercent = 50
    var curve = [20, 25, 35, 50, 70, 100]
    var lightPreset: UUID?

    var isBuiltin: Bool { [Self.quietID, Self.balancedID, Self.turboID].contains(id) }
    /// Built-in profiles keep their mode; only Quiet's curve can be edited.
    var modeEditable: Bool { !isBuiltin }
    var curveEditable: Bool { !isBuiltin || id == Self.quietID }
    var displayName: String { isBuiltin ? NSLocalizedString(name, comment: "profile name") : name }

    static let builtins: [PerfProfile] = [
        PerfProfile(id: quietID, name: "Quiet", symbol: "leaf", fanMode: .curve, curve: [20, 25, 35, 50, 70, 100]),
        PerfProfile(id: balancedID, name: "Balanced", symbol: "gauge.with.dots.needle.50percent", fanMode: .auto),
        PerfProfile(id: turboID, name: "Turbo", symbol: "flame", fanMode: .max),
    ]

    init(id: UUID = UUID(), name: String, symbol: String = "dial.medium", fanMode: FanMode = .auto,
         fixedPercent: Int = 50, curve: [Int] = [20, 25, 35, 50, 70, 100], lightPreset: UUID? = nil) {
        self.id = id; self.name = name; self.symbol = symbol; self.fanMode = fanMode
        self.fixedPercent = fixedPercent; self.curve = curve; self.lightPreset = lightPreset
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? "Profile"
        symbol = (try? c.decode(String.self, forKey: .symbol)) ?? "dial.medium"
        fanMode = (try? c.decode(FanMode.self, forKey: .fanMode)) ?? .auto
        fixedPercent = (try? c.decode(Int.self, forKey: .fixedPercent)) ?? 50
        let cv = (try? c.decode([Int].self, forKey: .curve)) ?? []
        curve = cv.count == Self.curveTemps.count ? cv : [20, 25, 35, 50, 70, 100]
        lightPreset = try? c.decode(UUID.self, forKey: .lightPreset)
    }

    /// Fan percent for a temperature, linearly interpolated between curve points.
    func percent(at temp: Double) -> Int {
        let t = Self.curveTemps
        if temp <= Double(t[0]) { return curve[0] }
        for i in 1..<t.count where temp <= Double(t[i]) {
            let k = (temp - Double(t[i - 1])) / Double(t[i] - t[i - 1])
            return Int((Double(curve[i - 1]) + Double(curve[i] - curve[i - 1]) * k).rounded())
        }
        return curve[curve.count - 1]
    }

    var summary: String {
        switch fanMode {
        case .fixed: return String(format: NSLocalizedString("Fans at %d%%", comment: ""), fixedPercent)
        default: return fanMode.title
        }
    }
}

/// What the turbo key does.
enum TurboAction: String, CaseIterable, Identifiable {
    case toggle, cycle, nothing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .toggle: return NSLocalizedString("Switch to a profile and back", comment: "")
        case .cycle: return NSLocalizedString("Cycle through profiles", comment: "")
        case .nothing: return NSLocalizedString("Do nothing", comment: "")
        }
    }
}

/// Use a profile while an app is open.
struct AppRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var bundleID: String
    var name: String
    var path: String
    var profile: UUID
}

struct SensorSample: Identifiable {
    let date: Date
    let cpuTemp: Int?
    let cpuRPM: Int?
    let gpuRPM: Int?
    var id: Date { date }
}
