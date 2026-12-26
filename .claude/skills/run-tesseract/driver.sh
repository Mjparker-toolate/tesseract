#!/usr/bin/env bash
# Agent driver for tesseract. Run from the repository root.
#
#   driver.sh build              configure (CMake+Ninja, tests on) and build the CLI
#   driver.sh data               download eng (LSTM+legacy) and osd models into tessdata/
#   driver.sh ocr [image] [args] OCR an image (default: a rendered sample), check text,
#                                write txt/hocr/tsv/pdf + boxes.png to $OUT
#   driver.sh api [image] [oem]  compile + run api_smoke.cpp against build/libtesseract.a
#   driver.sh test <name>...     build + run unit tests by target name (e.g. adaptive_test)
#   driver.sh test all           build every unit test and run ctest
#
# Env: OUT (default /tmp/tesseract-smoke), BUILD (default build), JOBS (default nproc)
set -euo pipefail

ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"
SKILL_DIR=.claude/skills/run-tesseract
BUILD=${BUILD:-build}
OUT=${OUT:-/tmp/tesseract-smoke}
JOBS=${JOBS:-$(nproc)}
TESSDATA="$ROOT/tessdata"
mkdir -p "$OUT"

die() { echo "driver: $*" >&2; exit 1; }
need_bin() { [ -x "$BUILD/bin/tesseract" ] || die "no $BUILD/bin/tesseract - run: $0 build"; }
need_data() { [ -s "$TESSDATA/eng.traineddata" ] || die "no tessdata/eng.traineddata - run: $0 data"; }

sample_image() {
  # Two lines of known text, rendered with ImageMagick. Expected OCR output is
  # checked verbatim by `ocr`/`api` when no image is given.
  local img="$OUT/sample.png"
  convert -size 900x200 xc:white -font DejaVu-Sans -pointsize 40 -fill black \
    -annotate +30+80 'The quick brown fox jumps' \
    -annotate +30+150 'over the lazy dog 12345.' "$img"
  echo "$img"
}
EXPECTED=$'The quick brown fox jumps\nover the lazy dog 12345.'

cmd_build() {
  if [ ! -f unittest/third_party/googletest/CMakeLists.txt ]; then
    git submodule update --init unittest/third_party/googletest
  fi
  cmake -S . -B "$BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_TRAINING_TOOLS=ON -DGRAPHICS_DISABLED=ON -DBUILD_TESTS=ON >/dev/null
  ninja -C "$BUILD" -j"$JOBS" tesseract
  "$BUILD/bin/tesseract" --version 2>&1 | head -2
}

cmd_data() {
  # tessdata (not tessdata_fast/_best): the only model set that includes the
  # legacy engine, which --oem 0/2 and most unit tests need. Use
  # raw.githubusercontent.com - github.com/.../raw/... is 403 behind the proxy.
  local base=https://raw.githubusercontent.com/tesseract-ocr/tessdata/main
  for lang in eng osd; do
    if [ ! -s "$TESSDATA/$lang.traineddata" ]; then
      curl -sSfL -o "$TESSDATA/$lang.traineddata" "$base/$lang.traineddata"
    fi
  done
  need_bin
  "$BUILD/bin/tesseract" --tessdata-dir "$TESSDATA" --list-langs
}

cmd_ocr() {
  need_bin; need_data
  local img="${1:-}"; [ $# -gt 0 ] && shift
  local check=0
  if [ -z "$img" ]; then img=$(sample_image); check=1; fi
  "$BUILD/bin/tesseract" "$img" "$OUT/out" --tessdata-dir "$TESSDATA" "$@" txt hocr tsv pdf
  cat "$OUT/out.txt"
  python3 "$SKILL_DIR/draw_boxes.py" "$img" "$OUT/out.tsv" "$OUT/boxes.png"
  if [ $check = 1 ]; then
    [ "$(sed '/^$/d' "$OUT/out.txt")" = "$EXPECTED" ] && echo "driver: OCR text matches expected" \
      || die "OCR text differs from expected"
  fi
  echo "driver: outputs in $OUT (out.txt out.hocr out.tsv out.pdf boxes.png)"
}

cmd_api() {
  need_bin; need_data
  local img="${1:-}"; local oem="${2:-3}"
  [ -z "$img" ] && img=$(sample_image)
  # Rebuild libtesseract in case sources changed, then relink the harness.
  ninja -C "$BUILD" -j"$JOBS" libtesseract >/dev/null
  # shellcheck disable=SC2046
  g++ -std=c++17 -O1 -Iinclude -I"$BUILD/include" "$SKILL_DIR/api_smoke.cpp" \
    "$BUILD/libtesseract.a" $(pkg-config --cflags --libs lept libarchive libcurl) \
    -fopenmp -lpthread -o "$OUT/api_smoke"
  "$OUT/api_smoke" "$TESSDATA" "$img" eng "$oem"
}

cmd_test() {
  [ $# -gt 0 ] || die "usage: $0 test <name_test>... | all"
  [ -f "$BUILD/build.ninja" ] || die "not configured - run: $0 build"
  if [ "$1" = all ]; then
    ninja -C "$BUILD" -j"$JOBS"
    # lstm_test, lstm_recode_test, lstm_squashed_test need langdata_lstm/ and
    # test/testdata training files; without them they loop forever printing
    # "Encoding of string failed!" and ctest's captured output exhausts RAM
    # (the kernel OOM-kills the run). Run them explicitly with `test lstm_test`.
    (cd "$BUILD" && ctest -j"$JOBS" --timeout 300 --output-on-failure \
      -E '^lstm_(recode_|squashed_)?test$')
    return
  fi
  ninja -C "$BUILD" -j"$JOBS" "$@"
  local rc=0 t
  for t in "$@"; do
    echo "=== $t"
    "$BUILD/bin/$t" --gtest_brief=1 || rc=1
  done
  return $rc
}

sub=${1:-}; [ $# -gt 0 ] && shift
case "$sub" in
  build|data|ocr|api|test) "cmd_$sub" "$@" ;;
  *) sed -n '2,11p' "$0"; exit 2 ;;
esac
