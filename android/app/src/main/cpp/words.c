// The words in a picture of grey pixels, by Tesseract (scripts/build_tesseract.sh), for the engine's Python in the walled-off
// reader (python/phone_host/eyes.py). A library of its own: the app itself never loads it, so nothing of Tesseract is there.
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>

#include <tesseract/capi.h>

#define EXPORT __attribute__((visibility("default")))

#define ENOUGH 15000000     // pixels: a letter at 300 to an inch has 8 million. A bigger picture is made smaller first, to save memory
#define LONGEST 32000       // a side Tesseract takes

// Turned clockwise by `turn` degrees, and made smaller by `by`: each new pixel is the middle of by x by old ones. NULL: no memory
static uint8_t *upright(const uint8_t *grey, int width, int height, int turn, int by, int *wide, int *high) {
    int across = width / by, down = height / by;
    *wide = turn % 180 ? down : across;
    *high = turn % 180 ? across : down;
    uint8_t *out = malloc((size_t)across * down);
    for (int y = 0; out && y < down; y++) {
        for (int x = 0; x < across; x++) {
            uint32_t sum = 0;
            for (int v = 0; v < by; v++) {
                const uint8_t *row = grey + ((size_t)y * by + v) * width + (size_t)x * by;
                for (int u = 0; u < by; u++) sum += row[u];
            }
            size_t to = turn == 0     ? (size_t)y * across + x
                        : turn == 90  ? (size_t)x * down + (down - 1 - y)
                        : turn == 180 ? (size_t)(down - 1 - y) * across + (across - 1 - x)
                                      : (size_t)(across - 1 - x) * down + y;
            out[to] = (uint8_t)(sum / ((uint32_t)by * by));
        }
    }
    return out;
}

// The words, as UTF-8, in *text, which words_free takes back; or -errno. grey: width x height bytes, 0 is black. turn: how far
// it has to be turned clockwise to stand upright, 0, 90, 180 or 270. data: English's, as tessdata_fast has it. most_ms: when
// so many thousandths of a second have gone it stops, and *text is what was read by then.
EXPORT int words_in(const uint8_t *grey, int width, int height, int turn, const char *data, int size, int most_ms, char **text) {
    int by = 1, wide, high, error = 0;
    *text = NULL;
    if (width < 1 || height < 1 || size < 1 || turn < 0 || turn > 270 || turn % 90) return -EINVAL;
    while ((int64_t)(width / by) * (height / by) > ENOUGH || width / by > LONGEST || height / by > LONGEST) by++;
    if (width / by < 1 || height / by < 1) return -EINVAL;
    uint8_t *picture = upright(grey, width, height, turn, by, &wide, &high);
    if (!picture) return -ENOMEM;
    TessBaseAPI *tesseract = TessBaseAPICreate();
    // What it has to say of the picture goes nowhere
    char *names[] = {"debug_file"}, *values[] = {"/dev/null"};
    if (TessBaseAPIInit5(tesseract, data, size, "eng", OEM_LSTM_ONLY, NULL, 0, names, values, 1, 0) != 0) {
        error = -EIO;
    } else {
        TessBaseAPISetPageSegMode(tesseract, PSM_AUTO);
        TessBaseAPISetImage(tesseract, picture, wide, high, 1, wide);   // a copy
    }
    free(picture);
    ETEXT_DESC *clock = error ? NULL : TessMonitorCreate();
    if (clock) {
        TessMonitorSetDeadlineMSecs(clock, most_ms);
        TessBaseAPIRecognize(tesseract, clock);   // its answer isn't needed: the words so far are there even if it was stopped
        TessMonitorDelete(clock);
    } else if (!error) {
        error = -ENOMEM;
    }
    if (!error && !(*text = TessBaseAPIGetUTF8Text(tesseract))) error = -EINVAL;
    TessBaseAPIDelete(tesseract);
    return error;
}

EXPORT void words_free(char *text) {
    TessDeleteText(text);
}
