# BooBoard for iOS (early)

The iPhone version of [BooBoard](https://booboard.com), the private keyboard that works offline and sends nothing
anywhere. The Android app lives at [knandu18/booboard](https://github.com/knandu18/booboard).

**Status:** an early test. The keyboard types English letters, numbers and symbols in BooBoard's dark glass look,
with shift, caps lock, a capital at the start of sentences, and a full stop on a double space. Predictions,
autocorrect and swipe come later. It is built and tried on GitHub's Macs with the iPhone simulator; it has not
been on a real iPhone yet.

**Privacy:** the keyboard never asks for Full Access, so iOS gives it no network and no shared storage. It only
reads the text around the cursor and types into the field.

## How it is built

- `Packages/BooKeys`: the keyboard's logic (layouts, shift, key positions) with tests (`swift test`), and `BooUI`,
  the SwiftUI keyboard drawn by both the keyboard and the app.
- `Keyboard/`: the keyboard extension. `App/`: the BooBoard app, which explains how to turn the keyboard on.
- `UITests/`: turns the keyboard on in the simulator, types with it and saves screenshots.
- `project.yml`: the Xcode project, generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- `.github/workflows/simulator.yml`: builds on every push and uploads the screenshots.

To build on a Mac: `brew install xcodegen`, `xcodegen generate`, then open `BooBoard.xcodeproj`.
Building on Windows or Linux for a real iPhone with [xtool](https://github.com/xtool-org/xtool) is planned.

## Licence

GPL-3.0-or-later, like the Android app. See [LICENSE](LICENSE).
