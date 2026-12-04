import SwiftUI
import Charts

struct PerformancePane: View {
    @EnvironmentObject var c: Controller
    @State private var editingID: UUID?
    @State private var confirmDelete = false

    private var editing: Binding<PerfProfile>? {
        let id = editingID ?? c.activeProfileID
        guard let i = c.perfProfiles.firstIndex(where: { $0.id == id }) else { return nil }
        return $c.perfProfiles[i]
    }

    var body: some View {
        Form {
            Section {
                ForEach(c.perfProfiles) { p in row(p) }
                HStack {
                    Button("New Profile") { editingID = c.addProfile() }
                    if let p = editing?.wrappedValue {
                        Button("Duplicate") { editingID = c.duplicate(p) }
                        Spacer()
                        Button("Delete…", role: .destructive) { confirmDelete = true }.disabled(p.isBuiltin)
                    }
                }
            } header: {
                Text("Profiles")
            } footer: {
                Text("Choose the active profile from the menu bar or with the turbo key.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            if let p = editing { ProfileEditor(profile: p) }

            Section {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow {
                        reading("CPU", c.cpuTemp.map { "\($0) °C" }, "thermometer.medium")
                        reading("CPU fan", c.cpuRPM.map { "\($0) RPM" }, "fan")
                    }
                    GridRow {
                        reading("System", c.sysTemp.map { "\($0) °C" }, "thermometer.medium")
                        reading("GPU fan", c.gpuRPM.map { "\($0) RPM" }, "fan")
                    }
                }
                if c.safetyActive {
                    Label("The CPU reached \(Controller.safetyOn) °C: fans are at maximum until it cools below \(Controller.safetyOff) °C.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else if let pct = c.fanPercent {
                    LabeledContent("Fan speed set by this profile", value: "\(pct)%")
                }
                HistoryCharts(samples: c.history)
            } header: {
                Text("Now")
            } footer: {
                Text("Last hour. With custom curves and fixed speeds, if the CPU reaches \(Controller.safetyOn) °C the fans go to maximum until it cools below \(Controller.safetyOff) °C.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear { c.sensorViewers += 1 }
        .onDisappear { c.sensorViewers = max(0, c.sensorViewers - 1) }
        .confirmationDialog(Text("Delete “\(editing?.wrappedValue.displayName ?? "")”?"), isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let id = editing?.wrappedValue.id { c.remove(id); editingID = nil }
            }
        } message: {
            Text("Automations that use this profile will stop using it.")
        }
    }

    private func row(_ p: PerfProfile) -> some View {
        let selected = (editingID ?? c.activeProfileID) == p.id
        return Button { editingID = p.id } label: {
            HStack {
                Image(systemName: p.symbol).frame(width: 22).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.displayName)
                    Text(p.summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if p.id == c.activeProfileID {
                    Text("Active").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Use") { c.select(p.id) }.controlSize(.small)
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.15) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(Text("Shows this profile's settings"))
    }

    private func reading(_ title: LocalizedStringKey, _ value: String?, _ symbol: String) -> some View {
        Group {
            Label(title, systemImage: symbol)
            Text(value ?? "—").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

private struct ProfileEditor: View {
    @EnvironmentObject var c: Controller
    @Binding var profile: PerfProfile

    var body: some View {
        Section {
            if profile.isBuiltin {
                LabeledContent("Name", value: profile.displayName)
            } else {
                TextField("Name", text: $profile.name)
            }
            Picker("Fans", selection: $profile.fanMode) {
                ForEach(FanMode.allCases) { Text($0.title).tag($0) }
            }
            .disabled(!profile.modeEditable)

            if profile.fanMode == .fixed {
                LabeledContent("Speed") {
                    HStack {
                        Slider(value: Binding(get: { Double(profile.fixedPercent) }, set: { profile.fixedPercent = Int($0) }),
                               in: 0...100, step: 5) { Text("Speed") }
                            .labelsHidden()
                        Text("\(profile.fixedPercent)%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            if profile.fanMode == .curve {
                CurveEditor(curve: $profile.curve, editable: profile.curveEditable, currentTemp: c.cpuTemp)
            }
            if profile.fanMode.isCustom && !c.driverSupportsCustomFans {
                Label("Custom fan speeds need driver 1.3 or later. Restart the Mac to finish installing it; until then this profile uses automatic fans.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            } else if profile.fanMode.isCustom && c.customFansSupported == false {
                Label("This laptop's firmware rejected custom fan speeds, so this profile uses automatic fans.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            Picker("Keyboard lighting", selection: $profile.lightPreset) {
                Text("Don't change").tag(UUID?.none)
                ForEach(c.presets) { Text($0.name).tag(Optional($0.id)) }
            }
        } header: {
            Text(profile.displayName)
        } footer: {
            if profile.id == PerfProfile.balancedID {
                Text("The firmware controls the fans, as in Windows.").font(.callout).foregroundStyle(.secondary)
            } else if profile.id == PerfProfile.turboID {
                Text("Fans at full speed and the turbo key lit.").font(.callout).foregroundStyle(.secondary)
            } else if c.presets.isEmpty {
                Text("Save lighting presets in the Lighting pane to link one to this profile.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// Fan curve: drag the points, or use the steppers below (also used by VoiceOver).
struct CurveEditor: View {
    @Binding var curve: [Int]
    let editable: Bool
    let currentTemp: Int?
    @State private var draft: [Int]?
    @State private var dragIndex: Int?

    private var shown: [Int] { draft ?? curve }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(Array(zip(PerfProfile.curveTemps, shown)), id: \.0) { t, p in
                    LineMark(x: .value("Temperature", t), y: .value("Fan speed", p))
                        .interpolationMethod(.linear)
                    PointMark(x: .value("Temperature", t), y: .value("Fan speed", p))
                        .symbolSize(editable ? 90 : 40)
                }
                if let t = currentTemp {
                    RuleMark(x: .value("Now", min(max(t, 35), 95)))
                        .foregroundStyle(.orange.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .center) {
                            Text("\(t) °C").font(.caption2).foregroundStyle(.orange)
                        }
                }
            }
            .chartXScale(domain: 35...95)
            .chartYScale(domain: 0...100)
            .chartXAxis { AxisMarks(values: PerfProfile.curveTemps) { v in
                AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)°") } } }
            .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { v in
                AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(editable ? drag(proxy, geo) : nil)
                }
            }
            .frame(height: 170)
            .accessibilityLabel(Text("Fan curve"))

            HStack(spacing: 0) {
                ForEach(PerfProfile.curveTemps.indices, id: \.self) { i in
                    VStack(spacing: 2) {
                        Text("\(PerfProfile.curveTemps[i]) °C").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 2) {
                            Text("\(shown[i])%").monospacedDigit().frame(minWidth: 34, alignment: .trailing)
                                .accessibilityHidden(true)
                            Stepper(value: Binding(get: { curve[i] }, set: { set(i, $0, commit: true) }), in: 0...100, step: 5) {
                                Text("Fan speed at \(PerfProfile.curveTemps[i]) °C")
                            }
                            .labelsHidden()
                            .accessibilityValue(Text("\(shown[i])%"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .disabled(!editable)
        }
        .padding(.vertical, 4)
    }

    private func drag(_ proxy: ChartProxy, _ geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let origin = geo[proxy.plotAreaFrame].origin
                let x = v.location.x - origin.x, y = v.location.y - origin.y
                if dragIndex == nil, let t: Double = proxy.value(atX: x) {
                    dragIndex = PerfProfile.curveTemps.indices.min { abs(Double(PerfProfile.curveTemps[$0]) - t) < abs(Double(PerfProfile.curveTemps[$1]) - t) ? true : false }
                }
                guard let i = dragIndex, let pct: Double = proxy.value(atY: y) else { return }
                set(i, Int((pct / 5).rounded()) * 5, commit: false)
            }
            .onEnded { _ in
                dragIndex = nil
                if let d = draft { curve = d }   // send to the fans once, when the drag ends
                draft = nil
            }
    }

    /// Keeps the curve rising: points to the right are at least this value, points to the left at most.
    private func set(_ i: Int, _ value: Int, commit: Bool) {
        var c = draft ?? curve
        let v = max(0, min(100, value))
        c[i] = v
        for j in c.indices where j > i { c[j] = max(c[j], v) }
        for j in c.indices where j < i { c[j] = min(c[j], v) }
        if commit { curve = c; draft = nil } else { draft = c }
    }
}

struct HistoryCharts: View {
    let samples: [SensorSample]

    var body: some View {
        if samples.count < 2 {
            Text("Collecting readings…").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("CPU temperature").font(.caption).foregroundStyle(.secondary)
                Chart(samples.filter { $0.cpuTemp != nil }) { s in
                    LineMark(x: .value("Time", s.date), y: .value("°C", s.cpuTemp ?? 0))
                        .foregroundStyle(.orange)
                }
                .chartYScale(domain: 30...100)
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute()) } }
                .frame(height: 90)
                Text("Fan speed").font(.caption).foregroundStyle(.secondary)
                Chart {
                    ForEach(samples.filter { $0.cpuRPM != nil }) { s in
                        LineMark(x: .value("Time", s.date), y: .value("RPM", s.cpuRPM ?? 0))
                            .foregroundStyle(by: .value("Fan", String(localized: "CPU fan")))
                    }
                    ForEach(samples.filter { $0.gpuRPM != nil }) { s in
                        LineMark(x: .value("Time", s.date), y: .value("RPM", s.gpuRPM ?? 0))
                            .foregroundStyle(by: .value("Fan", String(localized: "GPU fan")))
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute()) } }
                .frame(height: 90)
            }
        }
    }
}
