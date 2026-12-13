// LightCraft iOS bridge: the C interface of apps/lightcraft-ios/src/ffi.rs.
// Free everything returned with its own *_free function, exactly once.
// Use one editor from one thread at a time.
#ifndef LIGHTCRAFT_H
#define LIGHTCRAFT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct LcEditor LcEditor;

// Open a photo by its UTF-8 file path. NULL on failure (see lc_last_error).
LcEditor *lc_editor_open(const char *path);
void lc_editor_free(LcEditor *editor);

// Exposure in stops, -5 to 5. false on failure.
bool lc_editor_set_exposure(LcEditor *editor, double stops);

// Run an engine command (e.g. "develop.controls", "develop.set", "develop.reset") with JSON params
// (NULL = {}). Returns its JSON result, free with lc_string_free. NULL on failure.
char *lc_editor_command(LcEditor *editor, const char *id, const char *params);

// The parametric tone curve as JSON: {"y": [samples + 1 values], "splits": [3 values]}, all 0..1.
// Free with lc_string_free. NULL on failure.
char *lc_editor_curve(LcEditor *editor, uint32_t samples);

// JPEG of the photo, long_edge pixels on its longest side (0 = full size). NULL on failure.
uint8_t *lc_editor_render_jpeg(LcEditor *editor, uint32_t long_edge, uint8_t quality, size_t *out_len);
// Render with export options as JSON (NULL = {}; format defaults to JPEG), e.g.
// {"longEdge": 1600, "hdr": true} for a JPEG with an HDR gain map. NULL on failure.
uint8_t *lc_editor_render(LcEditor *editor, const char *params, size_t *out_len);
// As lc_editor_render, but straightened and not cropped (for the crop tool).
uint8_t *lc_editor_render_uncropped(LcEditor *editor, const char *params, size_t *out_len);
void lc_bytes_free(uint8_t *ptr, size_t len);

// The crop as JSON: {"rect": [x0,y0,x1,y1], "frame": [x0,y0,x1,y1], "angle": deg, "aspect": [w,h]|null}.
// rect relative to frame places the crop box on the last lc_editor_render_uncropped image.
// Free with lc_string_free. NULL on failure.
char *lc_editor_crop(LcEditor *editor);

// The last error on this thread, or NULL. Free with lc_string_free.
char *lc_last_error(void);
void lc_string_free(char *s);

#endif
