# Third-party notices

This extension bundles the following software in `vendor/tesseract/`.

| Component | Version / source | License |
|---|---|---|
| Tesseract.js (`tesseract.min.js`, `worker.min.js`) | npm `tesseract.js` 7.0.0 — https://github.com/naptha/tesseract.js | Apache License 2.0 (`vendor/tesseract/LICENSE-tesseract.js.md`) |
| tesseract.js-core (`core/*.wasm.js`) | npm `tesseract.js-core` — https://github.com/naptha/tesseract.js-core | Apache License 2.0 (`vendor/tesseract/LICENSE-tesseract.js-core`) |
| Japanese trained data (`lang/jpn.traineddata.gz`) | npm `@tesseract.js-data/jpn` (4.0.0_best_int), derived from tesseract-ocr/tessdata — https://github.com/tesseract-ocr/tessdata | npm package: MIT; original tessdata: Apache License 2.0 |
| Japanese vertical trained data (`lang/jpn_vert.traineddata.gz`) | npm `@tesseract.js-data/jpn_vert` (1.0.0, 4.0.0_best_int), derived from tesseract-ocr/tessdata — https://github.com/tesseract-ocr/tessdata | npm package: MIT; original tessdata: Apache License 2.0 |

Tesseract OCR itself (https://github.com/tesseract-ocr/tesseract) is licensed under the Apache License 2.0.

## Modifications

To pass browser add-on store checks, three unreachable fallback expressions that used the
Function constructor were replaced with `void 0`. They only run when `globalThis` is missing,
which never happens in supported browsers. Nothing else was changed.

| File | Original | Replaced with |
|---|---|---|
| `tesseract.min.js` | `Function("r","regeneratorRuntime = r")(o)` | `void 0` |
| `worker.min.js` | `Function("r","regeneratorRuntime = r")(i)` | `void 0` |
| `worker.min.js` | `return this\|\|new Function("return this")()` | `return this\|\|void 0` |

## Word list data (`lexicon_words.js`)

`lexicon_words.js` is a list of Japanese words generated from the following dictionaries and then
reviewed and filtered by hand. The generated word list is provided under the
**Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)** license,
as required by JMdict's licence. The rest of the extension stays under the MIT License.

| Source | Use | License |
|---|---|---|
| JMdict — © James William Breen and The Electronic Dictionary Research and Development Group (EDRDG), https://www.edrdg.org/jmdict/j_jmdict.html (via the `jamdict-data` package) | Japanese headwords, readings, parts of speech, usage tags and English glosses | CC BY-SA 4.0 (EDRDG licence: https://www.edrdg.org/edrdg/licence.html) |
| VADER sentiment lexicon — © C.J. Hutto, https://github.com/cjhutto/vaderSentiment | Sentiment scores of the English glosses, used to pick negative words | MIT License |

This publication has included material from the JMdict (EDICT, etc.) dictionary files in accordance
with the licence provisions of the Electronic Dictionaries Research Group.
The generator scripts are in `tools/lexgen/` of the source package.
