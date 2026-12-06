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

### Russian and Ukrainian

Built by the Android app's `tool/build_dictionary.dart` (with `tool/european/prepare_wordlist.py`) from the HeliBoard /
aosp-dictionaries word lists (https://codeberg.org/Helium314/aosp-dictionaries, raw files under `wordlists/`, retrieved
22 November 2026), and stored uncompressed like the other dictionaries:

| Language | Source file | Licence | Words | Next-word pairs |
|---|---|---|---|---|
| Russian (`ru`) | `main_ru__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) | about 78,000 | none |
| Ukrainian (`uk`) | `main_uk__experimental.combined` | CC BY 4.0 (Wortschatz Leipzig lists) | about 85,000 | none |

- Attribution: word lists by the Leipzig Corpora Collection (Wortschatz Leipzig), as credited by the aosp-dictionaries
  project. Only the most frequent words are kept; junk tokens were dropped by the builder.
- Keys are lower case and keep Cyrillic letters as they are (й and ё are not folded); the apostrophe ʼ (U+02BC) and ’
  match the plain apostrophe of words such as `м'ята`.
- Layout letters and accent lists follow the Android app's `assets/layouts/jcuken_ru.json` and `jcuken_uk.json`
  (written by the Android project, no third-party data): ё and ъ are held on е and ь in Russian; ґ, ї and ʼ are held
  on г, і and ь in Ukrainian.

## Emoji

Every file in `Emoji/` is made from the Android app's emoji data (https://github.com/knandu18/booboard,
`assets/emoji/`) by a one-off script that only rewrites it as plain text the keyboard reads without any library:

- `emoji_items.tsv`: 2,338 base emoji with their Emoji/Unicode version, group, English name and five skin-tone forms.
- `emoji_keywords_<language>.txt` for en, es, fr, de, pt (used for pt-BR and pt-PT), id, fil, ru and uk: keyword lists
  and short names. For the Latin-script languages an accent-free copy of each keyword is added, so "corazon" finds
  "corazón".
- Sources: Unicode Emoji 18.0 `emoji-test.txt` (https://unicode.org/Public/emoji/latest/emoji-test.txt, file dated
  2026-04-30) and the CLDR release-49 annotations (`common/annotations` and `common/annotationsDerived`,
  https://github.com/unicode-org/cldr/tree/release-49, published 2026-10-21).
- Licence: Unicode License v3 (https://www.unicode.org/license.txt). Unicode, CLDR and their data are copyright
  Unicode, Inc. and licensed under that licence, which is compatible with GPL-3.0-or-later.
- Modifications: reshaped only (skin-tone forms grouped under their base emoji, keywords indexed, tone forms
  folded into their base emoji). The keyboard hides emoji that the running iOS cannot draw yet.
- Nothing is downloaded at runtime: the keyboard has no network code.
