import Foundation
import IOKit

/// Talks to PredatorWMI.kext (IOService "PredatorWMIBridge"): keyboard lighting, sensors,
/// fan mode and WMI events (turbo key).
/// Protocol from acer-wmi / facer (Acer gaming WMI interface).
final class Keyboard {
    enum KBError: Error, LocalizedError {
        case driverNotLoaded, openFailed(kern_return_t), callFailed(UInt32, UInt64)
        var errorDescription: String? {
            switch self {
            case .driverNotLoaded: return NSLocalizedString("PredatorWMI driver is not loaded", comment: "")
            case .openFailed(let kr): return String(format: NSLocalizedString("Could not open driver (0x%x)", comment: ""), kr)
            case .callFailed(let m, let r): return String(format: NSLocalizedString("WMI method %u failed (0x%llx)", comment: ""), m, r)
            }
        }
    }

    private var conn: io_connect_t = 0

    var isConnected: Bool { conn != 0 }

    func connect() throws {
        if conn != 0 { return }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("PredatorWMIBridge"))
        guard svc != 0 else { throw KBError.driverNotLoaded }
        defer { IOObjectRelease(svc) }
        var c: io_connect_t = 0
        let kr = IOServiceOpen(svc, mach_task_self_, 0, &c)
        guard kr == KERN_SUCCESS else { throw KBError.openFailed(kr) }
        conn = c
    }

    deinit { if conn != 0 { IOServiceClose(conn) } }

    @discardableResult
    private func wmi(_ method: UInt32, _ input: [UInt8]) throws -> UInt64 {
        try connect()
        var scalarIn: UInt64 = UInt64(method)
        var out = [UInt64](repeating: 0, count: 3)
        var outCount: UInt32 = 3
        let kr = input.withUnsafeBytes { buf in
            IOConnectCallMethod(conn, 0, &scalarIn, 1, buf.baseAddress, buf.count,
                                &out, &outCount, nil, nil)
        }
        if kr != KERN_SUCCESS {
            // driver may have been reloaded: reconnect next time
            IOServiceClose(conn); conn = 0
            throw KBError.callFailed(method, UInt64(UInt32(bitPattern: kr)))
        }
        if out[2] != 0 { throw KBError.callFailed(method, out[2]) }
        return out[0]
    }

    private static func le64(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8((v >> (8 * UInt64($0))) & 0xff) } }

    private func enableZones() throws {
        try wmi(2, Self.le64(8 | (15 << 40)))
    }

    private func setMode(mode: UInt8, speed: UInt8, brightness: UInt8, direction: UInt8,
                         r: UInt8 = 0, g: UInt8 = 0, b: UInt8 = 0) throws {
        var p = [UInt8](repeating: 0, count: 16)
        p[0] = mode; p[1] = speed; p[2] = brightness; p[3] = mode == 3 ? 8 : 0
        p[4] = direction; p[5] = r; p[6] = g; p[7] = b; p[9] = 1
        try wmi(20, p)
    }

    /// colors: 4 zones, left to right.
    func setStatic(_ colors: [RGB], brightness: Int) throws {
        try enableZones()
        for (i, c) in colors.prefix(4).enumerated() {
            try wmi(6, [UInt8(1 << i), c.r, c.g, c.b, 0, 0, 0, 0])
        }
        try setMode(mode: 0, speed: 0, brightness: UInt8(clamping: brightness), direction: 0)
    }

    /// Fast path for app-driven animations: static mode must already be active.
    func setZonesOnly(_ colors: [RGB]) throws {
        for (i, c) in colors.prefix(4).enumerated() {
            try wmi(6, [UInt8(1 << i), c.r, c.g, c.b, 0, 0, 0, 0])
        }
    }

    func setZone(_ i: Int, _ c: RGB) throws {
        try wmi(6, [UInt8(1 << i), c.r, c.g, c.b, 0, 0, 0, 0])
    }

    func setEffect(_ effect: Effect, speed: Int, brightness: Int, direction: Int, color: RGB) throws {
        try enableZones()
        let c = effect.acceptsColor ? color : RGB(r: 0, g: 0, b: 0)
        try setMode(mode: effect.rawValue, speed: UInt8(clamping: speed),
                    brightness: UInt8(clamping: brightness), direction: UInt8(clamping: direction),
                    r: c.r, g: c.g, b: c.b)
    }

    // MARK: sensors and fans (GET_GAMING_SYS_INFO = 5, SET_GAMING_FAN_BEHAVIOR = 14)

    private func sysInfo(_ cmd: UInt64) throws -> UInt64 { try wmi(5, Self.le64(cmd)) }

    /// RPM of the CPU fan (cpu: true) or GPU-side fan.
    func fanRPM(cpu: Bool) throws -> Int { Int((try sysInfo(cpu ? 0x0201 : 0x0601) >> 8) & 0x1fff) }

    /// Temperature in °C: sensor 0x01 = CPU, 0x03 = system (external sensor 2).
    func temperature(sensor: UInt64) throws -> Int { Int((try sysInfo(sensor << 8 | 0x01) >> 8) & 0xff) }

    /// Fan behavior for 1 CPU fan + 1 GPU fan: auto (mode 1) or max (mode 2), as in acer-wmi.
    func setFans(max: Bool) throws {
        let mode: UInt64 = max ? 0xAA : 0x55
        try wmi(14, Self.le64(0x0F | mode << 16))
    }

    /// Turbo key LED.
    func setTurboLED(_ on: Bool) throws { try wmi(2, Self.le64(on ? 0x10001 : 0x1)) }

    // MARK: WMI events

    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var onEvent: ((UInt8, UInt8, UInt16) -> Void)?

    /// Calls handler(function, key, state) on the main thread for every Acer WMI event.
    func startEvents(_ handler: @escaping (UInt8, UInt8, UInt16) -> Void) {
        guard notifier == 0 else { return }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("PredatorWMIBridge"))
        guard svc != 0 else { return }
        defer { IOObjectRelease(svc) }
        onEvent = handler
        let port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        notifyPort = port
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddInterestNotification(port, svc, kIOGeneralInterest, { ref, _, type, arg in
            guard let ref, type == 0xE3FF_8051 /* iokit_vendor_specific_msg(0x51) */ else { return }
            let kb = Unmanaged<Keyboard>.fromOpaque(ref).takeUnretainedValue()
            let v = UInt32(truncatingIfNeeded: UInt(bitPattern: arg))
            kb.onEvent?(UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt16(v & 0xffff))
        }, ctx, &notifier)
    }

    func off() throws {
        try setMode(mode: 0, speed: 0, brightness: 0, direction: 0)
    }
}

struct RGB: Codable, Equatable {
    var r: UInt8, g: UInt8, b: UInt8
}

enum Effect: UInt8, CaseIterable, Codable, Identifiable {
    // Hardware effects supported by the keyboard firmware (same as PredatorSense).
    case breath = 1, neon = 2, wave = 3, shifting = 4, zoom = 5
    var id: UInt8 { rawValue }
    var name: String { NSLocalizedString(englishName, comment: "effect name") }
    var englishName: String {
        switch self {
        case .breath: return "Breath"
        case .neon: return "Neon"
        case .wave: return "Wave"
        case .shifting: return "Shifting"
        case .zoom: return "Zoom"
        }
    }
    var acceptsColor: Bool { [.breath, .shifting, .zoom].contains(self) }
    var hasDirection: Bool { [.wave, .shifting, .zoom].contains(self) }
}
