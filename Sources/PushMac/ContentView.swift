import PushAudio
import PushCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 10) {
                KnobRow(model: model)
                DisplayView(lines: model.screen.lines)
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { DisplayButtonRow(model: model, row: $0) }
                        PadGrid(model: model).padding(.top, 6)
                    }
                    SideButtons(model: model)
                }
            }
            .frame(width: 600)
            StatusPanel(model: model).frame(width: 290)
        }
        .padding(20)
        .fixedSize()
    }
}

/// The eight knobs above the display, and the volume knob on the right.
private struct KnobRow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<8, id: \.self) { knob in
                    KnobView(title: knob == 0 ? "Scale" : "", name: "Knob \(knob + 1)") {
                        model.receive(.knob(knob, delta: $0))
                    }
                    .opacity(knob == 0 ? 1 : 0.35)
                    .frame(maxWidth: .infinity)
                }
            }
            KnobView(title: "Volume", name: "Volume knob") { model.receive(.volumeKnob(delta: $0)) }
                .frame(width: 80)
        }
    }
}

/// Drag up or down to turn. Like the real knobs, it has no end position.
private struct KnobView: View {
    let title: String
    let name: String
    let onTurn: (Int) -> Void
    @State private var steps = 0
    @State private var stepsInDrag = 0
    private static let pointsPerStep = 3.0

    var body: some View {
        VStack(spacing: 3) {
            Circle()
                .fill(Color(white: 0.25))
                .overlay(alignment: .top) {
                    Capsule().fill(.white).frame(width: 3, height: 10).padding(.top, 3)
                }
                .rotationEffect(.degrees(Double(steps) * 4))
                .frame(width: 34, height: 34)
            Text(title.isEmpty ? " " : title).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let total = Int(-drag.translation.height / Self.pointsPerStep)
                    if total != stepsInDrag { turn(total - stepsInDrag) }
                    stepsInDrag = total
                }
                .onEnded { _ in stepsInDrag = 0 }
        )
        .help("Drag up or down to turn")
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAdjustableAction { turn($0 == .increment ? 4 : -4) }
    }

    private func turn(_ delta: Int) {
        steps += delta
        onTurn(delta)
    }
}

private struct DisplayView: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines.indices, id: \.self) { index in
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { segment in
                        Text(String(lines[index].dropFirst(segment * PushProtocol.segmentWidth).prefix(PushProtocol.segmentWidth)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(Color(red: 0.75, green: 0.9, blue: 1))
        .padding(10)
        .background(Color(red: 0.05, green: 0.1, blue: 0.2), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Push display")
    }
}

/// Reports the press and the release, unlike a normal button.
private struct PressArea<Content: View>: View {
    let onChange: (Bool) -> Void
    @ViewBuilder let content: Content
    @State private var isDown = false

    var body: some View {
        content
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isDown {
                            isDown = true
                            onChange(true)
                        }
                    }
                    .onEnded { _ in
                        isDown = false
                        onChange(false)
                    }
            )
    }
}

private struct DisplayButtonRow: View {
    @ObservedObject var model: AppModel
    let row: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<8, id: \.self) { column in
                let light = model.screen.controls[PushProtocol.displayButtonController(row: row, column: column)] ?? 0
                PressArea(onChange: { model.receive(.displayButton(row: row, column: column, down: $0)) }) {
                    RoundedRectangle(cornerRadius: 3).fill(color(light)).frame(height: 16)
                }
                .accessibilityLabel("Display button \(column + 1), row \(row + 1)")
            }
        }
    }

    private func color(_ light: UInt8) -> Color {
        switch light {
        case Light.off: Color.gray.opacity(0.2)
        case Light.topRowGreen, Light.padGreen: .green
        default: Color.gray.opacity(0.6)
        }
    }
}

private struct PadGrid: View {
    @ObservedObject var model: AppModel
    private static let mouseVelocity = 100

    var body: some View {
        VStack(spacing: 6) {
            ForEach((0..<8).reversed(), id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(0..<8, id: \.self) { column in pad(Pad(row: row, column: column)) }
                }
            }
        }
    }

    private func pad(_ pad: Pad) -> some View {
        PressArea(onChange: { model.receive($0 ? .padDown(pad, velocity: Self.mouseVelocity) : .padUp(pad)) }) {
            RoundedRectangle(cornerRadius: 5)
                .fill(color(model.screen.pads[pad.index]))
                .frame(height: 50)
                .overlay {
                    if let pressure = model.pressures[pad] {
                        Text("\(pressure)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                    }
                }
        }
        .accessibilityLabel("Pad row \(pad.row + 1), column \(pad.column + 1)")
    }

    private func color(_ light: UInt8) -> Color {
        switch light {
        case Light.padBlue: .blue
        case Light.padWhite: Color(white: 0.85)
        case Light.padGreen: .green
        default: Color.gray.opacity(0.2)
        }
    }
}

private struct SideButtons: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            button("Scales", .scales)
            shiftButton
            button("Accent", .accent)
            button("Octave +", .octaveUp)
            button("Octave -", .octaveDown)
        }
        .frame(width: 80)
    }

    /// A mouse cannot hold one button and click a different one, so this button stays down until the next click.
    private var shiftButton: some View {
        PressArea(onChange: { if $0 { model.receive(.button(.shift, down: light(.shift) != Light.buttonBright)) } }) {
            label("Shift", light(.shift))
        }
        .accessibilityAddTraits(.isButton)
    }

    private func button(_ title: String, _ button: PushButton) -> some View {
        PressArea(onChange: { model.receive(.button(button, down: $0)) }) { label(title, light(button)) }
            .accessibilityAddTraits(.isButton)
    }

    private func light(_ button: PushButton) -> UInt8 { model.screen.controls[button.rawValue] ?? 0 }

    private func label(_ title: String, _ light: UInt8) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 32)
            .foregroundStyle(light == Light.buttonBright ? Color.black : light == Light.off ? .secondary : .primary)
            .background(
                light == Light.buttonBright ? Color.orange : Color.gray.opacity(0.25),
                in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct StatusPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Push") {
                Text(model.connected ? "Connected" : "Not connected. Use the mouse on the pads.")
                if let error = model.midiError { Text(error).foregroundStyle(.red) }
                if model.sawChannelPressure {
                    Text("The Push sends one pressure for all pads. It did not accept the separate mode.")
                        .foregroundStyle(.red)
                }
            }
            section("Sound") {
                row("Output", model.sound.deviceName)
                row("Output delay", milliseconds(model.sound.outputDelay))
                row("Buffer in use", "\(model.sound.bufferFrames) samples")
                Picker("Buffer", selection: $model.bufferFrames) {
                    ForEach(SoundEngine.bufferChoices, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                if let error = model.sound.error { Text(error).foregroundStyle(.red) }
            }
            section("Latency test") {
                Toggle("One-pad test", isOn: $model.onePadTest)
                row("Hits", "\(model.stats.values.count) of \(LatencyStats.hitsNeeded)")
                row("Average", milliseconds(model.stats.average))
                row("Variation", milliseconds(model.stats.variation))
                row("Slowest", milliseconds(model.stats.slowest))
                row("Sound errors", "\(model.overloads)")
                if let passes = model.stats.passes {
                    Text(passes ? "The Mac part is in the limits." : "The Mac part is not in the limits.")
                        .foregroundStyle(passes ? .green : .red)
                }
                Text("These times start when the Mac gets the press. They do not include the Push. Use the phone recording for the full time.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Start again", action: model.resetTest)
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func milliseconds(_ value: Double?) -> String {
        value.map { String(format: "%.1f ms", $0) } ?? "-"
    }
}
