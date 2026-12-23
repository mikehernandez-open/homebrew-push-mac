import XCTest

@testable import PushCore

final class PadLayoutTests: XCTestCase {
    private func row(_ layout: PadLayout, _ row: Int) -> [Int?] {
        (0..<8).map { layout.note(for: Pad(row: row, column: $0)) }
    }

    func testScalesAreValid() {
        XCTAssertEqual(Set(Scale.all.map(\.name)).count, Scale.all.count)
        for scale in Scale.all {
            XCTAssertEqual(scale.steps.first, 0, scale.name)
            XCTAssertEqual(scale.steps, Set(scale.steps).sorted(), scale.name)
            XCTAssertLessThan(scale.steps.last!, 12, scale.name)
            XCTAssertLessThanOrEqual(scale.name.count, 16, scale.name)
        }
    }

    func testModesAreRotationsOfMajor() {
        let major = Scale.all[0].steps
        for (name, degree) in [("Dorian", 1), ("Phrygian", 2), ("Lydian", 3), ("Mixolydian", 4), ("Minor", 5), ("Locrian", 6)] {
            let rotated = (0..<7).map { (major[(degree + $0) % 7] - major[degree] + 12) % 12 }
            XCTAssertEqual(Scale.all.first { $0.name == name }?.steps, rotated, name)
        }
    }

    func testKeyButtonsCoverAllKeys() {
        XCTAssertEqual((Key.topRow + Key.bottomRow).sorted(), Array(0..<12))
    }

    func testCMajorInKey() {
        let layout = PadLayout()
        XCTAssertEqual(row(layout, 0), [36, 38, 40, 41, 43, 45, 47, 48])
        XCTAssertEqual(row(layout, 1), [41, 43, 45, 47, 48, 50, 52, 53])
        XCTAssertEqual(layout.note(for: Pad(row: 7, column: 7)), 84)
    }

    func testChromaticRowsAreFourths() {
        var layout = PadLayout()
        layout.inKey = false
        XCTAssertEqual(row(layout, 0), Array(36...43))
        XCTAssertEqual(row(layout, 1), Array(41...48))
        XCTAssertEqual(layout.role(of: Pad(row: 0, column: 0)), .root)
        XCTAssertEqual(layout.role(of: Pad(row: 0, column: 1)), .outOfScale)
        XCTAssertEqual(layout.role(of: Pad(row: 0, column: 2)), .inScale)
    }

    func testBottomLeftIsRootWhenNotFixed() {
        for inKey in [true, false] {
            for root in 0..<12 {
                var layout = PadLayout()
                layout.root = root
                layout.inKey = inKey
                XCTAssertEqual(layout.note(for: Pad(row: 0, column: 0)), 36 + root)
                XCTAssertEqual(layout.role(of: Pad(row: 0, column: 0)), .root)
            }
        }
    }

    func testFixedStartsAtFirstScaleNoteFromC() {
        for scale in Scale.all {
            for root in 0..<12 {
                var layout = PadLayout()
                layout.scale = scale
                layout.root = root
                layout.fixed = true
                let expected = (36..<48).first { scale.steps.contains(($0 - root + 24) % 12) }
                XCTAssertEqual(layout.note(for: Pad(row: 0, column: 0)), expected, "\(scale.name) \(root)")
            }
        }
        var layout = PadLayout()
        layout.fixed = true
        layout.inKey = false
        layout.root = 7
        XCTAssertEqual(row(layout, 0), Array(36...43))
    }

    func testInKeyShowsOnlyScaleNotesInOrder() {
        for scale in Scale.all {
            for root in 0..<12 {
                var layout = PadLayout()
                layout.scale = scale
                layout.root = root
                for index in 0..<8 {
                    let notes = row(layout, index).compactMap { $0 }
                    XCTAssertEqual(notes, notes.sorted())
                    XCTAssertEqual(Set(notes).count, 8)
                }
                XCTAssertFalse(Pad.all.contains { layout.role(of: $0) == .outOfScale })
            }
        }
    }

    func testArrangements() {
        // The notes of the first two pads to the right and the first two pads up.
        let expected: [(Arrangement, Bool, right: [Int], up: [Int])] = [
            (.fourthUp, true, [38, 40], [41, 47]), (.fourthRight, true, [41, 47], [38, 40]),
            (.thirdUp, true, [38, 40], [40, 43]), (.thirdRight, true, [40, 43], [38, 40]),
            (.sequentUp, true, [38, 40], [50, 64]), (.sequentRight, true, [50, 64], [38, 40]),
            (.fourthUp, false, [37, 38], [41, 46]), (.thirdRight, false, [40, 44], [37, 38]),
            (.sequentUp, false, [37, 38], [44, 52]),
        ]
        for (arrangement, inKey, right, up) in expected {
            var layout = PadLayout()
            layout.arrangement = arrangement
            layout.inKey = inKey
            XCTAssertEqual([1, 2].map { layout.note(for: Pad(row: 0, column: $0)) }, right, arrangement.rawValue)
            XCTAssertEqual([1, 2].map { layout.note(for: Pad(row: $0, column: 0)) }, up, arrangement.rawValue)
        }
    }

    func testSequentHasNoRepeatedNotes() {
        for inKey in [true, false] {
            var layout = PadLayout()
            layout.arrangement = .sequentUp
            layout.inKey = inKey
            let notes = Pad.all.compactMap(layout.note)
            XCTAssertEqual(Set(notes).count, notes.count)
        }
    }

    func testNotesOutsideMIDIRangeAreSilent() {
        var layout = PadLayout()
        layout.root = 11
        layout.octave = 4
        XCTAssertNil(layout.note(for: Pad(row: 7, column: 7)))
        XCTAssertEqual(layout.role(of: Pad(row: 7, column: 7)), .silent)
    }
}
