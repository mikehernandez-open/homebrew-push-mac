/// An instruction for the sound engine.
public enum SoundCommand: Equatable, Sendable {
    case noteOn(Int, velocity: Int)
    case noteOff(Int)
    case pressure(Int, Int)
    case volume(Double)
}

/// Changes events from the Push into sound commands, and keeps the lights and display correct.
///
/// Call `handle` first and send its result to the sound engine. Then call `updates` for the lights,
/// so that the lights never delay the sound. This class is not thread-safe.
public final class PushController {
    public private(set) var layout = PadLayout()
    public private(set) var volume = 0.8
    public private(set) var accent = false
    public private(set) var scaleMenuOpen = false
    /// In the scale menu, Shift shows the arrangements of the pads.
    public private(set) var shiftHeld = false
    public private(set) var pressures: [Pad: Int] = [:]
    /// True after the Push sends one pressure value for all pads.
    public private(set) var sawChannelPressure = false
    /// True when the lights or the display can be different from what the Push shows.
    public private(set) var needsUpdate = true

    /// In this mode, only the bottom-left pad plays, and it always plays middle C.
    public var onePadTest = false { didSet { needsUpdate = true } }
    public static let testPad = Pad(row: 0, column: 0)
    static let testNote = 60

    /// A button that is held longer than this goes back to its earlier state when released.
    static let holdTime = 0.5
    /// Knob movement for one step in the scale list.
    static let knobStep = 4

    /// The note that each held pad started. It stays the same if the scale changes during the hold.
    private var heldNotes: [Pad: Int] = [:]
    private var pressTimes: [PushButton: Double] = [:]
    private var knobMovement = 0
    private var sent: Surface?

    public init() {}

    // MARK: Input

    /// `time` is in seconds, from any fixed start.
    public func handle(_ event: PushEvent, time: Double) -> [SoundCommand] {
        if case .padPressure(let pad, let value) = event { return press(pad, value) }
        needsUpdate = true
        switch event {
        case .padDown(let pad, let velocity):
            return start(pad, velocity: accent ? 127 : velocity)
        case .padUp(let pad):
            return stop(pad)
        case .padPressure:
            return []
        case .channelPressure:
            sawChannelPressure = true
            return []
        case .volumeKnob(let delta):
            return setVolume(volume + Double(delta) / 100)
        case .button(let button, let down):
            handle(button, down: down, time: time)
        case .displayButton(let row, let column, true):
            if scaleMenuOpen { pressMenuButton(row: row, column: column) }
        case .displayButton:
            break
        case .knob(let knob, let delta):
            if scaleMenuOpen && knob == 0 { turnScaleKnob(delta) }
        }
        return []
    }

    public func setVolume(_ value: Double) -> [SoundCommand] {
        volume = min(1, max(0, value))
        needsUpdate = true
        return [.volume(volume)]
    }

    /// Stops all notes, for example when the Push is disconnected during a hold.
    public func releaseAll() -> [SoundCommand] {
        let notes = Set(heldNotes.values)
        heldNotes = [:]
        pressures = [:]
        needsUpdate = true
        return notes.sorted().map { .noteOff($0) }
    }

    private func note(for pad: Pad) -> Int? {
        guard onePadTest else { return layout.note(for: pad) }
        return pad == Self.testPad ? Self.testNote : nil
    }

    private func start(_ pad: Pad, velocity: Int) -> [SoundCommand] {
        let ended = stop(pad)
        guard let note = note(for: pad) else { return ended }
        // Two pads can have the same note. The second hit starts that note again.
        let retrigger: [SoundCommand] = heldNotes.values.contains(note) ? [.noteOff(note)] : []
        heldNotes[pad] = note
        return ended + retrigger + [.noteOn(note, velocity: velocity)]
    }

    private func stop(_ pad: Pad) -> [SoundCommand] {
        pressures[pad] = nil
        guard let note = heldNotes.removeValue(forKey: pad) else { return [] }
        return heldNotes.values.contains(note) ? [] : [.noteOff(note)]
    }

    private func press(_ pad: Pad, _ value: Int) -> [SoundCommand] {
        guard let note = heldNotes[pad] else { return [] }
        pressures[pad] = value
        // If two pads hold the same note, the stronger pressure applies.
        let strongest = heldNotes.filter { $0.value == note }.compactMap { pressures[$0.key] }.max() ?? value
        return [.pressure(note, strongest)]
    }

    private func handle(_ button: PushButton, down: Bool, time: Double) {
        switch button {
        case .shift:
            shiftHeld = down
        case .octaveUp, .octaveDown:
            guard down else { return }
            let octave = layout.octave + (button == .octaveUp ? 1 : -1)
            if PadLayout.octaveRange.contains(octave) { layout.octave = octave }
        case .accent, .scales:
            if down {
                pressTimes[button] = time
                toggle(button)
            } else if let start = pressTimes.removeValue(forKey: button), time - start > Self.holdTime {
                toggle(button)
            }
        }
    }

    private func toggle(_ button: PushButton) {
        if button == .accent { accent.toggle() } else { scaleMenuOpen.toggle() }
        knobMovement = 0
    }

    private func pressMenuButton(row: Int, column: Int) {
        if shiftHeld {
            if row == 0, column < Arrangement.allCases.count { layout.arrangement = Arrangement.allCases[column] }
            return
        }
        switch (row, column) {
        case (0, 0): moveScale(-1)
        case (1, 0): moveScale(1)
        case (0, 7): layout.fixed.toggle()
        case (1, 7): layout.inKey.toggle()
        default: layout.root = (row == 0 ? Key.topRow : Key.bottomRow)[column - 1]
        }
    }

    private func turnScaleKnob(_ delta: Int) {
        knobMovement += delta
        let steps = knobMovement / Self.knobStep
        knobMovement -= steps * Self.knobStep
        moveScale(steps)
    }

    private var scaleIndex: Int { Scale.all.firstIndex(of: layout.scale)! }

    private func moveScale(_ steps: Int) {
        layout.scale = Scale.all[min(Scale.all.count - 1, max(0, scaleIndex + steps))]
    }

    // MARK: Output

    /// Messages that prepare a Push after it connects.
    public func connectMessages() -> [[UInt8]] {
        sent = nil
        needsUpdate = true
        sawChannelPressure = false
        return [PushProtocol.userMode(true), PushProtocol.separatePadPressure(true)] + updates()
    }

    /// Messages that clear the Push and give it back to Live.
    public static func disconnectMessages() -> [[UInt8]] {
        Surface().messages(from: nil) + [PushProtocol.userMode(false)]
    }

    /// Messages for only the lights and display lines that changed.
    public func updates() -> [[UInt8]] {
        guard needsUpdate else { return [] }
        needsUpdate = false
        let surface = render()
        defer { sent = surface }
        return surface.messages(from: sent)
    }

    private func render() -> Surface {
        var surface = Surface()
        let sounding = Set(heldNotes.values)
        for pad in Pad.all {
            guard let note = note(for: pad) else { continue }
            if sounding.contains(note) {
                surface.pads[pad.index] = Light.padGreen
            } else if onePadTest {
                surface.pads[pad.index] = Light.padBlue
            } else {
                switch layout.role(of: pad) {
                case .root: surface.pads[pad.index] = Light.padBlue
                case .inScale: surface.pads[pad.index] = Light.padWhite
                case .outOfScale, .silent: break
                }
            }
        }
        surface.set(.scales, scaleMenuOpen ? Light.buttonBright : Light.buttonDim)
        surface.set(.shift, shiftHeld ? Light.buttonBright : Light.buttonDim)
        surface.set(.accent, accent ? Light.buttonBright : Light.buttonDim)
        surface.set(.octaveUp, layout.octave < PadLayout.octaveRange.upperBound ? Light.buttonDim : Light.off)
        surface.set(.octaveDown, layout.octave > PadLayout.octaveRange.lowerBound ? Light.buttonDim : Light.off)
        if !scaleMenuOpen {
            renderHome(&surface)
        } else if shiftHeld {
            renderArrangements(&surface)
        } else {
            renderMenu(&surface)
        }
        return surface
    }

    private func renderHome(_ surface: inout Surface) {
        let octave = layout.octave > 0 ? "+\(layout.octave)" : "\(layout.octave)"
        if onePadTest {
            surface.lines[0] = Self.segments(["One-pad test", "Hit the blue pad", "", ""])
        } else {
            surface.lines[0] = Self.segments([
                "Key \(Key.names[layout.root])", layout.scale.name,
                layout.inKey ? "In Key" : "Chromatic", "Octave \(octave)",
            ])
            surface.lines[1] = Self.segments(["", "", layout.arrangement.rawValue, ""])
        }
        surface.lines[3] = Self.segments([
            "", "", accent ? "Accent on" : "", "Volume \(Int((volume * 100).rounded()))%",
        ])
    }

    private func renderMenu(_ surface: inout Surface) {
        let next = scaleIndex + 1 < Scale.all.count ? " " + Scale.all[scaleIndex + 1].name : ""
        surface.lines[0] = Self.segments([">" + layout.scale.name, "", "", ""])
        surface.lines[1] = Self.segments([next, "", "", ""])

        for (row, keys) in [Key.topRow, Key.bottomRow].enumerated() {
            let labels = keys.map { ($0 == layout.root ? ">" : " ") + Key.names[$0] }
            let toggle = row == 0 ? (layout.fixed ? "Fixed On" : "FixedOff") : (layout.inKey ? "In Key" : "Chromat.")
            surface.lines[2 + row] = Self.columns([row == 0 ? "Scale -" : "Scale +"] + labels + [toggle])

            let dim = row == 0 ? Light.topRowDim : Light.padDimWhite
            let green = row == 0 ? Light.topRowGreen : Light.padGreen
            for column in 0..<8 {
                let selected: Bool
                switch column {
                case 0: selected = false
                case 7: selected = row == 0 ? layout.fixed : layout.inKey
                default: selected = keys[column - 1] == layout.root
                }
                surface.controls[PushProtocol.displayButtonController(row: row, column: column)] = selected ? green : dim
            }
        }
    }

    private func renderArrangements(_ surface: inout Surface) {
        surface.lines[0] = Self.segments(["Pad layout", "", "", ""])
        let labels = Arrangement.allCases.map { ($0 == layout.arrangement ? ">" : " ") + $0.rawValue }
        surface.lines[2] = Self.columns(labels + ["", ""])
        for (column, arrangement) in Arrangement.allCases.enumerated() {
            surface.controls[PushProtocol.displayButtonController(row: 0, column: column)] =
                arrangement == layout.arrangement ? Light.topRowGreen : Light.topRowDim
        }
    }

    /// Four texts, one for each group of 17 characters.
    private static func segments(_ texts: [String]) -> String {
        texts.map { fit($0, PushProtocol.segmentWidth) }.joined()
    }

    /// Eight texts, one above each button. Each group of 17 characters holds two, with a space between.
    private static func columns(_ texts: [String]) -> String {
        segments(stride(from: 0, to: 8, by: 2).map { fit(texts[$0], 8) + " " + fit(texts[$0 + 1], 8) })
    }

    private static func fit(_ text: String, _ width: Int) -> String {
        String(text.prefix(width)) + String(repeating: " ", count: max(0, width - text.count))
    }
}

/// All the lights and text on the Push.
struct Surface: Equatable {
    var pads = [UInt8](repeating: Light.off, count: 64)
    var controls: [UInt8: UInt8]
    var lines = [String](repeating: "", count: PushProtocol.displayLines)

    init() {
        let displayButtons = (0..<2).flatMap { row in
            (0..<8).map { PushProtocol.displayButtonController(row: row, column: $0) }
        }
        controls = Dictionary(
            uniqueKeysWithValues: (displayButtons + PushButton.allCases.map(\.rawValue)).map { ($0, Light.off) })
    }

    mutating func set(_ button: PushButton, _ value: UInt8) { controls[button.rawValue] = value }

    /// The messages that change `old` into this surface. With nil, all messages.
    func messages(from old: Surface?) -> [[UInt8]] {
        var result: [[UInt8]] = []
        for pad in Pad.all where old?.pads[pad.index] != pads[pad.index] {
            result.append(PushProtocol.padLight(pad, color: pads[pad.index]))
        }
        for (controller, value) in controls.sorted(by: { $0.key < $1.key }) where old?.controls[controller] != value {
            result.append(PushProtocol.controlLight(controller, value: value))
        }
        for (line, text) in lines.enumerated() where old?.lines[line] != text {
            result.append(PushProtocol.display(line: line, text: text))
        }
        return result
    }
}
