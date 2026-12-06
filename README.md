# BooBoard for iOS (early)

The iPhone version of [BooBoard](https://booboard.com), the private keyboard that works offline and sends nothing
anywhere. The Android app lives at [knandu18/booboard](https://github.com/knandu18/booboard).

**Status:** an early test. The keyboard types English letters, numbers and symbols in BooBoard's dark glass look,
with shift, caps lock, a capital at the start of sentences, and a full stop on a double space. It suggests words
as you type, fixes typos when you press space (delete right after undoes the fix) and suggests the next word,
using the same English dictionary and rules as the Android app. It learns the words you use (a new word after
two uses), never words that look like secrets, and nothing in email, web-address and number fields. Hold a
suggestion to never see it again or to forget everything learned. Swipe typing knows the 60,000 most common
words plus your own (the same matching as Android, with the word so far shown above your finger; the word paths are made once, in the background, and kept in
the keyboard's own storage). Languages: English, Spanish, French (AZERTY), German (QWERTZ), Portuguese
(Brazil and Portugal), Indonesian, Filipino, Russian and Ukrainian (ЙЦУКЕН); hold the space bar to switch, hold a
letter for its accents. Tap + next to a second language with the same alphabet to type in both at once
(suggestions, autocorrect and swipe use both). The emoji key opens emoji by category, recently used, skin tones and
search by word, and BooBoard's own clipboard: Copy saves the text you selected, tap it to paste in any app, pin what
you want to keep. It is built and tried on GitHub's Macs with the iPhone simulator; it has not been on a real iPhone
yet.

**Privacy:** the keyboard never asks for Full Access, so iOS gives it no network and no shared storage. It only
reads the text around the cursor and types into the field. That is also why it cannot see what you copy elsewhere:
its clipboard only holds what you save with its own Copy button. Learned words, recent emoji and the clipboard stay
in the keyboard's own storage, encrypted by iOS with the phone's passcode and left out of backups; deleting
BooBoard deletes them.

## How it is built

- `Packages/BooKeys`: the keyboard's logic (layouts, shift, key positions, dictionary reader, suggestions and
  autocorrect) with tests (`swift test`), and `BooUI`, the SwiftUI keyboard drawn by both the keyboard and the app.
- `Dictionaries/`: one dictionary per language, and `Emoji/`: the emoji list and search words (see
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).
- `Keyboard/`: the keyboard extension. `App/`: the BooBoard app, which explains how to turn the keyboard on.
- `UITests/`: turns the keyboard on in the simulator, types with it and saves screenshots.
- `project.yml`: the Xcode project, generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- `.github/workflows/simulator.yml`: builds on every push and uploads the screenshots.

To build on a Mac: `brew install xcodegen`, `xcodegen generate`, then open `BooBoard.xcodeproj`.
Building on Windows or Linux for a real iPhone with [xtool](https://github.com/xtool-org/xtool) is planned.

## Licence

GPL-3.0-or-later, like the Android app. See [LICENSE](LICENSE).
