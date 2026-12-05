# Third-party notices

BooBoard for iOS is GPL-3.0-or-later. It includes the following data.

## English dictionary (`Dictionaries/en.mdict`)

- The same file as the Android app's `assets/dict/en.mdict` (https://github.com/knandu18/booboard), stored
  uncompressed (the raw `MDCT` payload) so the keyboard can read it memory-mapped.
- Built by the Android app's `tool/build_dictionary.dart` into BooBoard's own MDICT format: about 147k words with
  frequencies, flags for possibly offensive words, apostrophe corrections and about 344k next-word pairs.
- Original list: AOSP LatinIME `dictionaries/en_US_wordlist.combined.gz`
  (https://android.googlesource.com/platform/packages/inputmethods/LatinIME/, commit
  `127336e9f29d69607eab55982324b210279ae8c5`). Build input: `wordlists/main_en_US.combined` from
  https://codeberg.org/Helium314/aosp-dictionaries, which comes from OpenBoard v1.4.5 `en_wordlist.combined.gz`
  (the same AOSP word set plus next-word pairs).
- License: Apache License 2.0 (LatinIME `NOTICE`), compatible with GPL-3.0-or-later.
- Modifications: NFC-normalised and cleaned (URLs, digits and stray punctuation removed), capped to 150k words by
  frequency, accent-folded keys merged, frequencies converted to log probabilities, and common English
  contractions added.
