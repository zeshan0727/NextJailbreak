// 3D styles for the time and date. Plain C on a coverage mask, so any font works and the same
// code runs on the Lock Screen, in Settings and in the build checks.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    NLLookClassic, NLLookBlock, NLLookArcade, NLLookComic, NLLookPaper, NLLookBalloon, NLLookJelly, NLLookCandy, NLLookClay,
    NLLookChrome, NLLookGold, NLLookRose, NLLookHologram, NLLookCarbon, NLLookGlass, NLLookIce, NLLookNeon, NLLookLava,
    NLLookMarble, NLLookWood, NLLookCarved, NLLookCount
} NLLook;

typedef struct {
    const char *name;
    uint32_t a, b;                  // its own colors, 0xRRGGBB
    const char *aName, *bName;      // what they paint; bName NULL when there is only one
    const char *font; int weight;   // the font it looks best in
} NLLookInfo;
const NLLookInfo *NLLookGet(int look);

typedef struct {
    int look;
    float depth;                    // 1 = as designed
    float light;                    // degrees: 0 from above, -90 from the left
    float shadow;                   // 0...1
    uint32_t a, b;                  // 0xRRGGBB
} NLLookOptions;

float NLLookReach(const NLLookOptions *o);    // solid parts beyond the letters, in font sizes
float NLLookMargin(const NLLookOptions *o);   // everything, with glow and shadow
// mask: coverage, w*h. em: font size in pixels. out: premultiplied RGBA, w*h*4. 0 when memory ran out.
int NLLookDraw(const uint8_t *mask, int w, int h, float em, const NLLookOptions *o, uint8_t *out);

#ifdef __cplusplus
}
#endif
