import XCTest

@testable import PushCore

/// Sends raw MIDI bytes to the controller, and gives its answers to a simulated Push.
private struct Rig {
    let controller = PushController()
    var push = SimulatedPush()
    var time = 0.0

    init() { deliver(controller.connectMessages()) }

    mutating func deliver(_ messages: [[UInt8]], file: StaticString = #filePath, line: UInt = #line) {
        for message in messages { XCTAssertTrue(push.receive(message), "\(message)", file: file, line: line) }
    }

    @discardableResult
    mutating func send(_ status: UInt8, _ data1: UInt8, _ data2: UInt8, after delay: Double = 0.1) -> [SoundCommand] {
        time += delay
        guard let event = PushEvent(status: status, data1: data1, data2: data2) else { return [] }
        let sound = controller.handle(event, time: time)
        deliver(controller.updates())
        return sound
    }

    mutating func tap(_ controller: UInt8) {
        send(0xB0, controller, 127)
        send(0xB0, controller, 0)
    }

    func light(_ row: Int, _ column: Int) -> UInt8 { push.pads[Pad(row: row, column: column).index] }
}

final class PushControllerTests: XCTestCase {
    func testConnectSetsModesLightsAndDisplay() {
        let rig = Rig()
        XCTAssertTrue(rig.push.userMode)
        XCTAssertTrue(rig.push.separatePressure)
        XCTAssertEqual(rig.light(0, 0), Light.padBlue)
        XCTAssertEqual(rig.light(0, 1), Light.padWhite)
        XCTAssertEqual(rig.light(0, 7), Light.padBlue)
        XCTAssertEqual(rig.push.lines[0], "Key C            Major            In Key           Octave 0         ")
        XCTAssertTrue(rig.push.lines[3].contains("Volume 80%"))
    }

    func testExactSetupBytes() {
        XCTAssertEqual(PushProtocol.userMode(true), [0xF0, 0x47, 0x7F, 0x15, 0x62, 0, 1, 1, 0xF7])
        XCTAssertEqual(PushProtocol.separatePadPressure(true), [0xF0, 0x47, 0x7F, 0x15, 0x5C, 0, 1, 0, 0xF7])
        let line = PushProtocol.display(line: 3, text: "Hi é")
        XCTAssertEqual(line.count, 77)
        XCTAssertEqual(Array(line.prefix(12)), [0xF0, 0x47, 0x7F, 0x15, 0x1B, 0, 0x45, 0, 72, 105, 32, 63])
    }

    func testHitForceAndRelease() {
        var rig = Rig()
        XCTAssertEqual(rig.send(0x90, 36, 90), [.noteOn(36, velocity: 90)])
        XCTAssertEqual(rig.light(0, 0), Light.padGreen)
        XCTAssertEqual(rig.send(0x80, 36, 0), [.noteOff(36)])
        XCTAssertEqual(rig.light(0, 0), Light.padBlue)
        rig.send(0x90, 36, 90)
        XCTAssertEqual(rig.send(0x90, 36, 0), [.noteOff(36)])
    }

    func testKnobTouchMakesNoSound() {
        var rig = Rig()
        for note in UInt8(0)...35 { XCTAssertEqual(rig.send(0x90, note, 127), []) }
        XCTAssertEqual(rig.send(0x90, 100, 127), [])
    }

    func testSameNoteOnTwoPads() {
        var rig = Rig()
        // F is pad 4 of row 1 and pad 1 of row 2.
        rig.send(0x90, 39, 80)
        XCTAssertEqual(rig.light(1, 0), Light.padGreen)
        XCTAssertEqual(rig.send(0x90, 44, 100), [.noteOff(41), .noteOn(41, velocity: 100)])
        XCTAssertEqual(rig.send(0x80, 39, 0), [])
        XCTAssertEqual(rig.light(0, 3), Light.padGreen)
        XCTAssertEqual(rig.send(0x80, 44, 0), [.noteOff(41)])
        XCTAssertEqual(rig.light(0, 3), Light.padWhite)
    }

    func testPressureIsSeparateForEachPad() {
        var rig = Rig()
        rig.send(0x90, 36, 80)
        rig.send(0x90, 38, 80)
        XCTAssertEqual(rig.send(0xA0, 36, 30), [.pressure(36, 30)])
        XCTAssertEqual(rig.send(0xA0, 38, 99), [.pressure(40, 99)])
        XCTAssertEqual(rig.controller.pressures, [Pad(index: 0): 30, Pad(index: 2): 99])
        XCTAssertEqual(rig.send(0xA0, 50, 99), [], "a pad that is not held")
        XCTAssertFalse(rig.controller.sawChannelPressure)
        rig.send(0xD0, 50, 0)
        XCTAssertTrue(rig.controller.sawChannelPressure)
    }

    func testScaleMenuKeysAndScales() {
        var rig = Rig()
        rig.tap(58)
        XCTAssertTrue(rig.controller.scaleMenuOpen)
        XCTAssertEqual(rig.push.controls[58], Light.buttonBright)
        XCTAssertTrue(rig.push.lines[0].hasPrefix(">Major"))
        XCTAssertTrue(rig.push.lines[1].hasPrefix(" Minor"))
        XCTAssertTrue(rig.push.lines[2].hasPrefix("Scale -  >C       "))

        rig.tap(22)  // G
        XCTAssertEqual(rig.controller.layout.root, 7)
        XCTAssertEqual(rig.push.controls[22], Light.topRowGreen)
        XCTAssertEqual(rig.send(0x90, 36, 80), [.noteOn(43, velocity: 80)])
        rig.send(0x80, 36, 0)

        rig.tap(104)  // Bb
        XCTAssertEqual(rig.controller.layout.root, 10)
        rig.tap(102)
        XCTAssertEqual(rig.controller.layout.scale.name, "Minor")
        rig.tap(20)
        rig.tap(20)
        XCTAssertEqual(rig.controller.layout.scale.name, "Major")
        rig.send(0xB0, 71, 4)
        XCTAssertEqual(rig.controller.layout.scale.name, "Minor")
        rig.send(0xB0, 71, 124)
        XCTAssertEqual(rig.controller.layout.scale.name, "Major")

        rig.tap(109)
        XCTAssertFalse(rig.controller.layout.inKey)
        XCTAssertEqual(rig.light(0, 1), Light.off)
        rig.tap(27)
        XCTAssertTrue(rig.controller.layout.fixed)

        rig.tap(58)
        XCTAssertFalse(rig.controller.scaleMenuOpen)
        XCTAssertEqual(rig.push.controls[22], Light.off)
        let root = rig.controller.layout.root
        rig.tap(22)
        XCTAssertEqual(rig.controller.layout.root, root, "the menu is closed")
    }

    func testEveryKeyButtonSelectsTheKeyInItsLabel() {
        var rig = Rig()
        rig.tap(58)
        for (row, first) in [(0, UInt8(20)), (1, UInt8(102))] {
            for column in 1...6 {
                rig.tap(first + UInt8(column))
                let line = Array(rig.push.lines[2 + row])
                let start = column / 2 * 17 + column % 2 * 9
                let label = String(line[start..<(start + 8)]).trimmingCharacters(in: .whitespaces)
                XCTAssertEqual(label, ">" + Key.names[rig.controller.layout.root])
            }
        }
    }

    func testShiftShowsTheArrangements() {
        var rig = Rig()
        rig.tap(58)
        rig.send(0xB0, 49, 127)
        XCTAssertTrue(rig.push.lines[2].hasPrefix(">4th ^    4th >"))
        rig.tap(21)
        XCTAssertEqual(rig.controller.layout.arrangement, .fourthRight)
        XCTAssertEqual(rig.push.controls[21], Light.topRowGreen)
        XCTAssertEqual(rig.controller.layout.root, 0, "the key does not change")
        rig.send(0xB0, 49, 0)
        XCTAssertTrue(rig.push.lines[2].hasPrefix("Scale -  >C"))
        XCTAssertEqual(rig.send(0x90, 37, 80), [.noteOn(41, velocity: 80)])
    }

    func testHoldOpensMenuOnlyWhileHeld() {
        var rig = Rig()
        rig.send(0xB0, 58, 127)
        XCTAssertTrue(rig.controller.scaleMenuOpen)
        rig.send(0xB0, 58, 0, after: 0.8)
        XCTAssertFalse(rig.controller.scaleMenuOpen)
    }

    func testScaleChangeDuringAHoldStopsTheCorrectNote() {
        var rig = Rig()
        rig.send(0x90, 38, 80)  // E
        rig.tap(58)
        rig.tap(102)  // Minor, so this pad is now Eb
        XCTAssertEqual(rig.send(0x80, 38, 0), [.noteOff(40)])
        XCTAssertEqual(rig.send(0x90, 38, 80), [.noteOn(39, velocity: 80)])
    }

    func testAccent() {
        var rig = Rig()
        rig.tap(57)
        XCTAssertEqual(rig.send(0x90, 36, 20), [.noteOn(36, velocity: 127)])
        rig.tap(57)
        XCTAssertEqual(rig.send(0x90, 37, 20), [.noteOn(38, velocity: 20)])
    }

    func testOctaveButtonsStopAtTheLimit() {
        var rig = Rig()
        rig.tap(55)
        XCTAssertEqual(rig.send(0x90, 36, 80), [.noteOn(48, velocity: 80)])
        for _ in 0..<10 { rig.tap(55) }
        XCTAssertEqual(rig.controller.layout.octave, 4)
        XCTAssertEqual(rig.push.controls[55], Light.off)
        for _ in 0..<10 { rig.tap(54) }
        XCTAssertEqual(rig.controller.layout.octave, -3)
        XCTAssertEqual(rig.push.controls[54], Light.off)
    }

    func testVolumeKnob() {
        var rig = Rig()
        XCTAssertEqual(rig.send(0xB0, 79, 127), [.volume(0.79)])
        XCTAssertTrue(rig.push.lines[3].contains("Volume 79%"))
        for _ in 0..<5 { rig.send(0xB0, 79, 63) }
        XCTAssertEqual(rig.controller.volume, 1)
    }

    func testOnePadTest() {
        var rig = Rig()
        rig.controller.onePadTest = true
        rig.deliver(rig.controller.updates())
        XCTAssertEqual(rig.push.pads.filter { $0 != 0 }, [Light.padBlue])
        XCTAssertEqual(rig.send(0x90, 36, 80), [.noteOn(60, velocity: 80)])
        XCTAssertEqual(rig.send(0x90, 37, 80), [])
    }

    func testOnlyChangesAreSent() {
        let controller = PushController()
        _ = controller.connectMessages()
        XCTAssertEqual(controller.updates(), [])
        _ = controller.handle(.padDown(Pad(index: 1), velocity: 80), time: 0)
        // D is on one pad of row 1 only, so one light changes.
        XCTAssertEqual(controller.updates(), [[0x90, 37, Light.padGreen]])
        _ = controller.handle(.padPressure(Pad(index: 1), 50), time: 0)
        XCTAssertEqual(controller.updates(), [])
    }

    func testDisconnectReleasesNotesAndClearsThePush() {
        var rig = Rig()
        rig.send(0x90, 36, 80)
        rig.send(0x90, 38, 80)
        XCTAssertEqual(rig.controller.releaseAll(), [.noteOff(36), .noteOff(40)])
        rig.deliver(PushController.disconnectMessages())
        XCTAssertFalse(rig.push.userMode)
        XCTAssertTrue(rig.push.pads.allSatisfy { $0 == 0 })
    }

    func testUniversalPacketWords() {
        XCTAssertEqual(PushEvent(universalPacketWord: 0x2090_245A), .padDown(Pad(index: 0), velocity: 90))
        XCTAssertNil(PushEvent(universalPacketWord: 0x3016_4700), "SysEx")
        XCTAssertNil(PushEvent(universalPacketWord: 0x10F8_0000), "clock")
    }

    func testPortName() {
        XCTAssertTrue(PushProtocol.isUserPort(name: "Ableton Push User Port"))
        XCTAssertFalse(PushProtocol.isUserPort(name: "Ableton Push Live Port"))
        XCTAssertFalse(PushProtocol.isUserPort(name: "Ableton Push 2 User Port"))
    }

    func testRandomInputLeavesNoStuckNotes() {
        var random = SystemRandomNumberGenerator()
        var rig = Rig()
        var sounding: [Int: Int] = [:]
        func apply(_ commands: [SoundCommand]) {
            for command in commands {
                switch command {
                case .noteOn(let note, _):
                    XCTAssertNil(sounding[note], "note \(note) started twice")
                    sounding[note] = 1
                case .noteOff(let note):
                    XCTAssertNotNil(sounding.removeValue(forKey: note), "note \(note) was not on")
                default: break
                }
            }
        }
        let controls = [20...27, 102...109, 54...58, 71...79].flatMap { $0.map(UInt8.init) }
        for _ in 0..<5000 {
            let status = [0x90, 0x80, 0xA0, 0xB0].randomElement(using: &random)!
            let data1 = status == 0xB0 ? controls.randomElement(using: &random)! : UInt8.random(in: 0...127, using: &random)
            apply(rig.send(UInt8(status), data1, .random(in: 0...127, using: &random)))
        }
        for note in UInt8(36)...99 { apply(rig.send(0x80, note, 0)) }
        XCTAssertTrue(sounding.isEmpty)
    }

    func testLatencyStats() {
        var stats = LatencyStats()
        XCTAssertNil(stats.average)
        for index in 0..<50 { stats.add(index % 2 == 0 ? 5 : 6) }
        XCTAssertEqual(stats.average!, 5.5, accuracy: 0.001)
        XCTAssertEqual(stats.variation!, 0.505, accuracy: 0.001)
        XCTAssertEqual(stats.passes, true)
        stats.add(300)
        XCTAssertEqual(stats.passes, false)
    }
}
