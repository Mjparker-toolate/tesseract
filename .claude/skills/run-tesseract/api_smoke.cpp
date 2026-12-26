// Direct-invocation harness: calls libtesseract's C++ API (TessBaseAPI)
// without the CLI. Usage: api_smoke <tessdata-dir> <image> [lang] [oem]
// Prints the recognized text, mean confidence, and one line per word
// with its bounding box and confidence (via ResultIterator).
#include <tesseract/baseapi.h>
#include <tesseract/resultiterator.h>
#include <leptonica/allheaders.h>
#include <cstdio>
#include <cstdlib>
#include <memory>

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: %s <tessdata-dir> <image> [lang] [oem]\n", argv[0]);
    return 2;
  }
  const char *lang = argc > 3 ? argv[3] : "eng";
  auto oem = static_cast<tesseract::OcrEngineMode>(argc > 4 ? atoi(argv[4]) : 3);
  tesseract::TessBaseAPI api;
  if (api.Init(argv[1], lang, oem) != 0) {
    fprintf(stderr, "Init failed (tessdata=%s lang=%s oem=%d)\n", argv[1], lang, oem);
    return 1;
  }
  Pix *pix = pixRead(argv[2]);
  if (!pix) { fprintf(stderr, "cannot read %s\n", argv[2]); return 1; }
  api.SetImage(pix);
  std::unique_ptr<char[]> text(api.GetUTF8Text());
  printf("TEXT:\n%s", text.get());
  printf("MEAN_CONF: %d\n", api.MeanTextConf());
  std::unique_ptr<tesseract::ResultIterator> it(api.GetIterator());
  const auto level = tesseract::RIL_WORD;
  if (it) do {
    std::unique_ptr<char[]> w(it->GetUTF8Text(level));
    if (!w) continue;
    int x1, y1, x2, y2;
    it->BoundingBox(level, &x1, &y1, &x2, &y2);
    printf("WORD %-12s conf=%5.1f box=%d,%d,%d,%d\n", w.get(), it->Confidence(level), x1, y1, x2, y2);
  } while (it->Next(level));
  api.End();
  pixDestroy(&pix);
  return 0;
}
