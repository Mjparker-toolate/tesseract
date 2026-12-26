---
name: run-tesseract
description: Build, run, test and drive the tesseract OCR engine (CLI and libtesseract C++ API) in this repo. Use when asked to build tesseract, run OCR on an image, check a change in src/ works end to end, run or add unit tests (unittest/*_test.cc), call TessBaseAPI directly, or get a picture of what OCR detected.
---

Tesseract is a C++ OCR engine: a `tesseract` CLI plus `libtesseract`.
Drive it with `.claude/skills/run-tesseract/driver.sh`. It builds with CMake and
Ninja, downloads models, runs OCR on a known sample image and checks the text,
draws the detected word boxes onto a PNG, calls the C++ API directly, and
builds and runs gtest unit tests by name. Run every command from the repo root.

## Prerequisites (Ubuntu 24.04)

```bash
sudo apt-get update
sudo apt-get install -y libleptonica-dev libarchive-dev libcurl4-openssl-dev libpango1.0-dev libicu-dev pkg-config
sudo apt-get install -y imagemagick python3-pil fonts-dejavu-core   # sample image + boxes.png
```

You also need CMake 3.22 or later, Ninja and g++. This container has CMake 3.28,
and the apt package gives leptonica 1.82, which builds fine.

## Build and data

```bash
.claude/skills/run-tesseract/driver.sh build   # ~70 s on 4 cores; also inits the googletest submodule
.claude/skills/run-tesseract/driver.sh data    # eng + osd models into tessdata/ (gitignored)
```

`build` configures `build/` with `-DBUILD_TESTS=ON -DBUILD_TRAINING_TOOLS=ON
-DGRAPHICS_DISABLED=ON` and builds only the `tesseract` target. Libraries and
tests are built later, as each subcommand needs them.

## Run (agent path)

```bash
D=.claude/skills/run-tesseract/driver.sh
$D ocr                                   # render sample, OCR, assert exact text
$D ocr test/testing/phototest.tif --psm 3   # any image; extra args go to tesseract
$D api                                   # TessBaseAPI via api_smoke.cpp, LSTM engine
$D api "" 0                              # same, legacy engine (--oem 0)
$D test adaptive_test intproto_test      # build + run named unit tests
$D test all                              # every test via ctest (see baseline below)
```

- **`ocr`** writes `out.txt`, `out.hocr`, `out.tsv`, `out.pdf` and **`boxes.png`**
  to `/tmp/tesseract-smoke/`. You can change the folder with `OUT=`.
  - In `boxes.png`, word boxes are red with their confidence, and text lines are blue.
  - Open it with the Read tool to see segmentation or layout changes, not just the text.
  - With no image argument, it fails unless the text is exactly
    `The quick brown fox jumps` / `over the lazy dog 12345.`
- **`api`** rebuilds `libtesseract`, links `api_smoke.cpp` against
  `build/libtesseract.a` and prints `TEXT:`, `MEAN_CONF:` and one `WORD ... conf= box=`
  line per word.
  - Use it for changes inside `src/`. Edit `api_smoke.cpp` to call whatever API you
    are testing.
- **`test <name>`** takes any target named after `unittest/<name>.cc`.
  - Most recent commits here touch `src/classify` and `unittest/`, so this is the
    usual loop: edit, then `$D test <x>_test`.
  - New `*_test.cc` files are picked up by a glob, but only after re-running
    `$D build`, which runs cmake again.

To use the CLI directly: `build/bin/tesseract img.png - --tessdata-dir tessdata -l eng`.

## Test baseline (this container, without the full test data)

- **Test data:** run `git submodule update --init --depth 1 test` (33 MB) first. It
  provides `test/testing/*.tif`.
- **Result:** `$D test all` passes 55 of 67 tests and exits non-zero. All 12 failures
  are missing data, not bugs:
  - **Models it can't find:** `heb`, `vie`, `chi_tra`, `jpn`, `script/Latin`, and the
    `tessdata_fast/` and `tessdata_best/` folders.
  - **Training data it can't find:** `langdata_lstm/`.
  - **Failing tests:** apiexample, baseapi, baseapi_thread, lang_model, layout,
    loadlang, lstmtrainer, mastertrainer, osd, progress, resultiterator and
    unicharcompress.
  - **Full data:** CI clones `github.com/egorpugin/tessdata` next to the repo to
    provide it. That wasn't done here.
- **Compare against this list:** if a test outside it fails, your change caused it.

## Gotchas

- **The test binaries read models from the source folder `tessdata/`, not from
  `--tessdata-dir`.** This is hard-coded at compile time
  (`-DTESSDATA_DIR=.../unittest/../tessdata`). When a model is missing, most tests
  print `Error opening data file` and then **SKIP**, so they look like passes. That's
  why `data` puts models in `tessdata/`.
- **Only the `tessdata` model repo includes the legacy engine.** `tessdata_fast` and
  `tessdata_best` don't.
  - With them, `--oem 0` and many tests fail with
    `Tesseract (legacy) engine requested, but components are not present`.
  - `data` downloads the 23 MB legacy-capable `eng`, which also works for LSTM.
- **The LSTM tests make the test run run out of memory.** Without `langdata_lstm/`,
  `lstm_test`, `lstm_recode_test` and `lstm_squashed_test` spin forever printing
  `Encoding of string failed!`.
  - ctest's buffered output grows until the kernel kills the whole run with `Killed`.
  - `test all` excludes them and sets `--timeout 300`.
  - To run one anyway, use `$D test lstm_squashed_test` with `timeout`.
- **Some error messages are expected.** `Bad read of adapted class!` (adaptive_test)
  and `illegal class id 32767 in inttemp` (intproto_test) come from negative-path
  tests that pass.
- **`test all` leaves a `tmp/` folder in the repo root.** Some tests write files like
  `*.unicharset.encoding.txt` and `eng/eng.unicharset` there. It isn't gitignored, so
  run `rm -rf tmp` before committing.
- **`api` needs `-fopenmp` when linking.** The static `libtesseract.a` was built with
  OpenMP, plus leptonica, libarchive and libcurl. A plain `g++ ... -ltesseract` gives
  undefined-reference errors.

## Troubleshooting

- **`curl: (22) The requested URL returned error: 403` when downloading models**: the
  agent proxy blocks `github.com/<org>/<repo>/raw/...`. Use
  `raw.githubusercontent.com/tesseract-ocr/tessdata/main/<lang>.traineddata`, which
  `data` already does.
- **`Package lept was not found in the pkg-config search path`**: install
  `libleptonica-dev`.
- **`driver: no tessdata/eng.traineddata - run: ... data`**: run `data`. The models
  are gitignored (`*.traineddata`), so a fresh clone has none.
