# Third-party notices

BooBoard for iOS is GPL-3.0-or-later. It includes the following data.

## Dictionaries

Every `Dictionaries/<language>.mdict` is the same file as the Android app's `assets/dict/<language>.mdict`
(https://github.com/knandu18/booboard), stored uncompressed (the raw `MDCT` payload) so the keyboard can read it
memory-mapped. Build details are in the Android app's THIRD_PARTY_NOTICES.md.

### English (`en.mdict`)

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

### Spanish, French, German, Portuguese, Indonesian, Filipino

Built by the Android app's `tool/build_dictionary.dart` from the HeliBoard / aosp-dictionaries word lists
(https://codeberg.org/Helium314/aosp-dictionaries, raw files under `wordlists/`, retrieved 22 November 2026):

| Language | Source file | Licence |
|---|---|---|
| Spanish (`es`) | `main_es__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) |
| French (`fr`) | `main_fr__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) |
| German (`de`) | `main_de.combined` | CC BY 4.0 (Wortschatz Leipzig lists) |
| Portuguese, Brazil (`pt-BR`) | `main_pt_BR.combined` | See the note below |
| Portuguese, Portugal (`pt-PT`) | `main_pt_PT__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) |
| Indonesian (`id`) | `main_id__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) |
| Filipino (`fil`) | `main_tl__experimental.combined` | CC BY-SA 4.0 (FrequencyWords by Hermit Dave) |

- Attribution: word lists by the Leipzig Corpora Collection (Wortschatz Leipzig), as credited by the
  aosp-dictionaries project. Only the most frequent words are kept; next-word data is kept where it fits.
- Filipino: the Tagalog list "created from github hermitdave Frequencywords repo"
  (https://github.com/hermitdave/FrequencyWords, OpenSubtitles 2018 word frequencies), licensed CC BY-SA 4.0 by
  Hermit Dave; `fil.mdict` is shared under the same licence. It includes English words people mix into Filipino.
- Portuguese, Brazil: `main_pt_BR` is the AOSP pt_BR list (2014) as patched by joaohcopetti in
  https://github.com/joaohcopetti/aosp-dict-pt-br-patched. AOSP is Apache-2.0, but that repository states no
  licence for the patched list; its licence is still to be confirmed (the same open item as in the Android app).
- Layout letters and accent lists follow the Android app's `assets/layouts/` (qwerty, qwerty_es, azerty, qwertz).
