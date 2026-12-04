import SwiftUI
import AppKit

enum LightMode: String, Codable { case staticColor, effect, animated, off }

struct LightState: Codable, Equatable {
    var mode: LightMode = .staticColor
    var zones: [RGB] = Array(repeating: RGB(r: 255, g: 0, b: 0), count: 4)
    var linkZones = true
    var brightness = 100
    var effect: Effect = .wave
    var speed = 4
    var direction = 1
    var effectColor = RGB(r: 255, g: 0, b: 0)
    var softEffect: SoftEffect = .rainbowWave
    var palette: [RGB] = [RGB(r: 255, g: 0, b: 0), RGB(r: 0, g: 80, b: 255), RGB(r: 160, g: 0, b: 255)]
    var fps = 20

    init() {}
    // Tolerant decoding: unknown/missing fields fall back to defaults.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = LightState()
        mode = (try? c.decode(LightMode.self, forKey: .mode)) ?? def.mode
        zones = (try? c.decode([RGB].self, forKey: .zones)) ?? def.zones
        linkZones = (try? c.decode(Bool.self, forKey: .linkZones)) ?? def.linkZones
        brightness = (try? c.decode(Int.self, forKey: .brightness)) ?? def.brightness
        effect = (try? c.decode(Effect.self, forKey: .effect)) ?? def.effect
        speed = (try? c.decode(Int.self, forKey: .speed)) ?? def.speed
        direction = (try? c.decode(Int.self, forKey: .direction)) ?? def.direction
        effectColor = (try? c.decode(RGB.self, forKey: .effectColor)) ?? def.effectColor
        softEffect = (try? c.decode(SoftEffect.self, forKey: .softEffect)) ?? def.softEffect
        palette = (try? c.decode([RGB].self, forKey: .palette)) ?? def.palette
        fps = (try? c.decode(Int.self, forKey: .fps)) ?? def.fps
    }

    /// Approximate zone colors, used for previews and the menu bar icon.
    var approximateColors: [RGB] {
        switch mode {
        case .staticColor: return linkZones ? Array(repeating: zones[0], count: 4) : zones
        case .effect:
            return effect.acceptsColor ? Array(repeating: effectColor, count: 4)
                : [RGB(r: 255, g: 0, b: 0), RGB(r: 0, g: 255, b: 0), RGB(r: 0, g: 80, b: 255), RGB(r: 160, g: 0, b: 255)]
        case .animated:
            let p = palette.isEmpty ? [RGB(r: 255, g: 255, b: 255)] : palette
            return (0..<4).map { p[$0 % p.count] }
        case .off: return []
        }
    }
}

/// A saved keyboard lighting setup ("lighting preset"). Stored under the "profiles" key for compatibility.
struct LightPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var state: LightState
}

extension RGB {
    var color: Color { Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
    var nsColor: NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .red
        r = UInt8(clamping: Int((n.redComponent * 255).rounded()))
        g = UInt8(clamping: Int((n.greenComponent * 255).rounded()))
        b = UInt8(clamping: Int((n.blueComponent * 255).rounded()))
    }
}
