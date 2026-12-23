# Push Mac

A Mac app that plays the Ableton Push 1 without Ableton Live. This is the first small version: a latency test, the scales, and the pad layout.

## Build and open the app

You need macOS 15 or later, and Xcode 27 or its command line tools (`xcode-select --install`).

```sh
git clone https://github.com/mikehernandez-open/homebrew-push-mac.git
cd homebrew-push-mac
scripts/build-app.sh
open "build/Push Mac.app"
```

The app works without a Push. Click the pads on the screen to play.

## Controls

| Control | Function |
| --- | --- |
| Pads | Play the scale. A harder hit is louder. |
| Scales | Opens the scale menu. Press it again to close the menu, or hold it to open the menu only for that time. |
| Buttons below the display, in the scale menu | Button 1 selects the scale. Buttons 2 to 7 select the key. Button 8 changes Fixed (top row) and In Key or Chromatic (bottom row). |
| Shift, in the scale menu | Hold it to select the pad layout with buttons 1 to 6: fourths, thirds, or all notes in sequence. The usual layout is `4th ^`: one row up is a fourth. |
| Knob 1, in the scale menu | Selects the scale. |
| Octave up and down | Move all the pads one octave. |
| Accent | Gives all notes the maximum force. |
| Volume knob | Changes the main volume. |

On the screen, drag a knob up or down to turn it. Click Shift one time to hold it, and click it again to release it.

Pad lights: blue is the root, white is in the scale, and green is a note that plays.

## Latency test

1. Connect wired headphones, and connect the Push directly to the Mac.
2. Turn on **One-pad test**. Only the bottom-left pad has a light.
3. Hit that pad 50 times. The app shows the average and the variation for the Mac part of the delay.
4. Record 50 hits with a phone near the pad and the headphones. The time between the finger sound and the note is the full delay. The target is 10 ms or less, with a variation of approximately 1 ms.
5. Select a different buffer to compare. If "Sound errors" increases, the buffer is too small.

To test pressure, turn off **One-pad test** and hold two pads. Each pad on the screen must show its own number.

## Tests

`swift test` tests the logic with a simulated Push, and also runs on Linux. `swift run -c release push-audio-check` tests the piano sound, and runs only on a Mac.

There is no official list of Push 1 messages. The values in `Sources/PushCore/PushProtocol.swift` need a test on a real Push.

## Code

| Folder | Contents |
| --- | --- |
| `Sources/PushCore` | Scales, pad layout, Push messages, lights, and the simulated Push |
| `Sources/PushAudio` | Sound engine and latency measurement |
| `Sources/PushMac` | App window and USB connection |
