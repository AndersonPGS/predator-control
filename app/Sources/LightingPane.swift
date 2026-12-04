import SwiftUI

private let swatchColors: [RGB] = [
    RGB(r: 255, g: 0, b: 0), RGB(r: 255, g: 96, b: 0), RGB(r: 255, g: 220, b: 0),
    RGB(r: 0, g: 255, b: 0), RGB(r: 0, g: 255, b: 220), RGB(r: 0, g: 80, b: 255),
    RGB(r: 160, g: 0, b: 255), RGB(r: 255, g: 0, b: 160), RGB(r: 255, g: 255, b: 255),
]

private let swatchNames = ["Red", "Orange", "Yellow", "Green", "Cyan", "Blue", "Purple", "Pink", "White"]

struct Swatches: View {
    @Binding var color: RGB
    var body: some View {
        HStack(spacing: 6) {
            ForEach(swatchColors.indices, id: \.self) { i in
                let selected = swatchColors[i] == color
                Button { color = swatchColors[i] } label: {
                    Circle().fill(swatchColors[i].color).frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 2 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(swatchNames[i])))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            ColorPicker("Custom color", selection: Binding(get: { color.color }, set: { color = RGB($0) }),
                        supportsOpacity: false).labelsHidden()
        }
    }
}

/// The keyboard with its 4 lighting zones.
struct KeyboardPreview: View {
    let colors: [RGB]
    var body: some View {
        let lit = colors.count == 4
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 4)
                    .fill(lit ? colors[i].color : Color.secondary.opacity(0.15))
                    .overlay(KeyRows().opacity(0.35))
            }
        }
        .padding(6)
        .frame(height: 64)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85)))
        .accessibilityElement()
        .accessibilityLabel(Text("Keyboard preview"))
    }

    private struct KeyRows: View {
        var body: some View {
            VStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 1.5).stroke(Color.black, lineWidth: 1) }
                    }
                }
            }
            .padding(3)
        }
    }
}

struct LightingPane: View {
    @EnvironmentObject var c: Controller
    @State private var presetName = ""

    var body: some View {
        Form {
            Section {
                KeyboardPreview(colors: c.preview)
            }
            Section {
                Picker("Mode", selection: $c.state.mode) {
                    Text("Static").tag(LightMode.staticColor)
                    Text("Built-in").tag(LightMode.effect)
                    Text("Animated").tag(LightMode.animated)
                    Text("Off").tag(LightMode.off)
                }
                .pickerStyle(.segmented)

                switch c.state.mode {
                case .staticColor: staticControls
                case .effect: effectControls
                case .animated: animatedControls
                case .off: EmptyView()
                }

                if c.state.mode != .off {
                    LabeledContent("Brightness") {
                        HStack {
                            Image(systemName: "sun.min").accessibilityHidden(true)
                            Slider(value: intBinding(\.brightness), in: 0...100, step: 5) { Text("Brightness") }
                                .labelsHidden()
                            Image(systemName: "sun.max").accessibilityHidden(true)
                        }
                    }
                }
            } footer: {
                if c.state.mode == .animated {
                    Text("Animated effects run while PredatorControl is open.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(c.presets) { p in
                    HStack {
                        KeyboardDots(colors: p.state.approximateColors)
                        Text(p.name)
                        Spacer()
                        Button("Apply") { c.load(p) }
                        Button { c.delete(p) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Delete \(p.name)"))
                    }
                }
                HStack {
                    TextField("Preset name", text: $presetName, prompt: Text("For example, Night")).onSubmit(save)
                    Button("Save Current Lighting", action: save)
                        .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Presets")
            } footer: {
                Text("Presets appear in the menu bar menu and can be linked to performance profiles.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear { c.previewLive = true }
        .onDisappear { c.previewLive = false }
    }

    private func save() { c.savePreset(named: presetName); presetName = "" }

    @ViewBuilder private var staticControls: some View {
        Toggle("Same color on all zones", isOn: $c.state.linkZones)
        if c.state.linkZones {
            LabeledContent("Color") { Swatches(color: $c.state.zones[0]) }
        } else {
            ForEach(0..<4, id: \.self) { i in
                LabeledContent("Zone \(i + 1)") { Swatches(color: $c.state.zones[i]) }
            }
        }
    }

    @ViewBuilder private var effectControls: some View {
        Picker("Effect", selection: $c.state.effect) {
            ForEach(Effect.allCases) { Text($0.name).tag($0) }
        }
        speedSlider
        if c.state.effect.hasDirection {
            Picker("Direction", selection: $c.state.direction) {
                Text("Right to left").tag(1); Text("Left to right").tag(2)
            }
        }
        if c.state.effect.acceptsColor { LabeledContent("Color") { Swatches(color: $c.state.effectColor) } }
    }

    @ViewBuilder private var animatedControls: some View {
        Picker("Effect", selection: $c.state.softEffect) {
            ForEach(SoftEffect.available) { Text($0.name).tag($0) }
        }
        if c.state.softEffect.usesSpeed { speedSlider }
        if c.state.softEffect.usesPalette {
            ForEach(c.state.palette.indices, id: \.self) { i in
                LabeledContent("Color \(i + 1)") {
                    HStack {
                        Swatches(color: $c.state.palette[i])
                        Button { c.state.palette.remove(at: i) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).disabled(c.state.palette.count < 2)
                            .accessibilityLabel(Text("Remove color \(i + 1)"))
                    }
                }
            }
            if c.state.palette.count < 4 {
                Button("Add Color") { c.state.palette.append(RGB(r: 255, g: 255, b: 255)) }
            }
        }
        if c.state.softEffect.isMusic {
            Text("Reacts to any sound playing on the Mac. The first time, macOS asks to allow system audio recording; if the lights don't react, enable PredatorControl in Privacy & Security > Screen & System Audio Recording.")
                .font(.callout).foregroundStyle(.secondary)
        }
        if !c.state.softEffect.slow && !c.state.softEffect.isMusic {
            Picker("Smoothness", selection: $c.state.fps) {
                Text("Light").tag(10); Text("Balanced").tag(20); Text("Smooth").tag(30)
            }
        }
    }

    private var speedSlider: some View {
        LabeledContent("Speed") {
            HStack {
                Slider(value: intBinding(\.speed), in: 1...9, step: 1) { Text("Speed") }.labelsHidden()
                Text("\(c.state.speed)").monospacedDigit().frame(width: 18, alignment: .trailing)
            }
        }
    }

    private func intBinding(_ kp: WritableKeyPath<LightState, Int>) -> Binding<Double> {
        Binding(get: { Double(c.state[keyPath: kp]) }, set: { c.state[keyPath: kp] = Int($0) })
    }
}

/// Four small dots with a preset's colors.
struct KeyboardDots: View {
    let colors: [RGB]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(colors.count == 4 ? colors[i].color : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 14)
            }
        }
        .accessibilityHidden(true)
    }
}
