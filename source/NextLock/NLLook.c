#include "NLLook.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

static const NLLookInfo kLooks[NLLookCount] = {
    {"Classic", 0xFFFFFF, 0, "Color", 0, "Original", 5},
    {"Block", 0xFFF3E0, 0xEE4B3A, "Face Color", "Side Color", "Avenir Next", 8},
    {"Arcade", 0xFF2E93, 0xFFD23F, "Top Color", "Bottom Color", "Futura", 7},
    {"Comic", 0xFFDB2D, 0xE8352E, "Face Color", "Side Color", "Avenir Next Condensed", 8},
    {"Paper Layers", 0xE76F51, 0x1F2A44, "Front Color", "Back Color", "Avenir Next Condensed", 8},
    {"Balloon", 0xFF4684, 0, "Color", 0, "System Rounded", 7},
    {"Jelly", 0x17C964, 0, "Color", 0, "System Rounded", 8},
    {"Candy Cane", 0xE3263E, 0xFFF8F4, "Stripe Color", "Base Color", "System Rounded", 8},
    {"Clay", 0x7FD0C2, 0, "Color", 0, "System Rounded", 8},
    {"Chrome", 0xE6EDF8, 0, "Tint", 0, "System Rounded", 7},
    {"Gold", 0xE9B443, 0, "Metal Color", 0, "System Serif / New York", 8},
    {"Rose Gold", 0xEDA898, 0, "Metal Color", 0, "System Rounded", 6},
    {"Hologram", 0xFFFFFF, 0, "Tint", 0, "System", 8},
    {"Carbon", 0xD3DBE4, 0x1A1D23, "Edge Color", "Fiber Color", "System", 8},
    {"Glass", 0xFFFFFF, 0, "Tint", 0, "System Rounded", 7},
    {"Ice", 0x8FD6FF, 0, "Color", 0, "System", 8},
    {"Neon Tube", 0xFF2FA8, 0, "Light Color", 0, "System Rounded", 3},
    {"Lava", 0xFF5A1A, 0x241A17, "Glow Color", "Rock Color", "System", 8},
    {"Marble", 0xF6F3EE, 0x6A6E78, "Stone Color", "Vein Color", "System Serif / New York", 8},
    {"Wood", 0xC98B4A, 0x5E3315, "Light Grain", "Dark Grain", "System Rounded", 8},
    {"Carved", 0x000000, 0, "Fill Color", 0, "System", 7},
};
const NLLookInfo *NLLookGet(int look) { return &kLooks[look > 0 && look < NLLookCount ? look : 0]; }

#pragma mark - Small helpers

typedef struct { float r, g, b; } RGB;
static inline float clamp(float v, float a, float b) { return v < a ? a : (v > b ? b : v); }
static inline float sat(float v) { return clamp(v, 0, 1); }
static inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
static inline float step_(float a, float b, float v) { float t = sat((v - a) / (b - a)); return t * t * (3 - 2 * t); }
static inline RGB rgb(uint32_t h) { return (RGB){((h >> 16) & 255) / 255.f, ((h >> 8) & 255) / 255.f, (h & 255) / 255.f}; }
static inline RGB mix(RGB a, RGB b, float t) { return (RGB){mixf(a.r, b.r, t), mixf(a.g, b.g, t), mixf(a.b, b.b, t)}; }
static inline RGB mul(RGB a, float k) { return (RGB){a.r * k, a.g * k, a.b * k}; }
static inline RGB mul3(RGB a, RGB b) { return (RGB){a.r * b.r, a.g * b.g, a.b * b.b}; }
static const RGB kWhite = {1, 1, 1}, kBlack = {0, 0, 0};
// One color, lit: -1 deep shade, 0 the color itself, 1 bright.
static RGB shade(RGB c, float t) {
    if (t >= 0) return mix(c, mix(c, kWhite, 0.62f), sat(t));
    RGB d = {c.r * c.r * 0.38f + c.r * 0.12f, c.g * c.g * 0.30f + c.g * 0.08f, c.b * c.b * 0.34f + c.b * 0.14f};
    return mix(c, d, sat(-t));
}
typedef struct { float at; RGB c; } Stop;
static RGB ramp(const Stop *s, int n, float t) {
    if (t <= s[0].at) return s[0].c;
    for (int i = 1; i < n; i++) if (t <= s[i].at) return mix(s[i - 1].c, s[i].c, (t - s[i - 1].at) / (s[i].at - s[i - 1].at));
    return s[n - 1].c;
}
static float hash2(int x, int y) { uint32_t n = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u; n = (n ^ (n >> 13)) * 1274126177u; return ((n ^ (n >> 16)) & 0xFFFFFF) / 16777215.f; }
static float noise(float x, float y) {
    int ix = (int)floorf(x), iy = (int)floorf(y); float fx = x - ix, fy = y - iy;
    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy);
    return mixf(mixf(hash2(ix, iy), hash2(ix + 1, iy), fx), mixf(hash2(ix, iy + 1), hash2(ix + 1, iy + 1), fx), fy);
}
static float fbm(float x, float y, int octaves) { float v = 0, a = 0.5f, sum = 0; for (int i = 0; i < octaves; i++) { v += a * noise(x, y); sum += a; x = x * 2.03f + 17.1f; y = y * 2.01f + 9.7f; a *= 0.5f; } return v / sum; }

#pragma mark - Planes

typedef struct {
    int w, h, x0, y0, x1, y1;       // x0...y1: the letters
    float em, lx, ly;               // lx, ly point at the light
    float vx, vy, vz, hx, hy, hz;   // light and highlight directions in space
    float *sd, *nx, *ny, *nz, *soft, *out;
    void *owned[16]; int count;
} Work;
static float *plane(Work *k, size_t n) { float *p = k->count < 16 ? calloc(n, sizeof(float)) : NULL; if (p) k->owned[k->count++] = p; return p; }
static void drop(Work *k, float *p) { for (int i = 0; i < k->count; i++) if (k->owned[i] == p) { free(p); k->owned[i] = k->owned[--k->count]; return; } }

static void box(const float *a, float *b, int w, int h, int r) {   // sideways, and turns the picture
    float k = 1.f / (2 * r + 1);
    for (int y = 0; y < h; y++) {
        const float *s = a + (size_t)y * w; float sum = s[0] * (r + 1);
        for (int i = 1; i <= r; i++) sum += s[i < w ? i : w - 1];
        for (int x = 0; x < w; x++) { b[(size_t)x * h + y] = sum * k; sum += s[x + r + 1 < w ? x + r + 1 : w - 1] - s[x - r > 0 ? x - r : 0]; }
    }
}
static int blur(float *a, int w, int h, float sigma) {   // in place, close to a Gaussian
    if (sigma < 0.4f) return 1;
    float *t = malloc((size_t)w * h * sizeof(float)); if (!t) return 0;
    float ideal = sqrtf(4 * sigma * sigma + 1); int r = (int)(ideal / 2); if (r < 1) r = 1;
    for (int i = 0; i < 3; i++) { box(a, t, w, h, r); box(t, a, h, w, r); }
    free(t); return 1;
}
static inline float at(const float *p, int w, int h, float x, float y) {
    x = clamp(x, 0, w - 1.001f); y = clamp(y, 0, h - 1.001f);
    int ix = (int)x, iy = (int)y; float fx = x - ix, fy = y - iy; const float *q = p + (size_t)iy * w + ix;
    return mixf(mixf(q[0], q[1], fx), mixf(q[w], q[w + 1], fx), fy);
}

// Distance to the nearest seed (Felzenszwalb).
static void line(float *f, float *d, int *v, float *z, int n) {
    int k = 0; v[0] = 0; z[0] = -1e20f; z[1] = 1e20f;
    for (int q = 1; q < n; q++) {
        float s;
        do { int r = v[k]; s = ((f[q] + (float)q * q) - (f[r] + (float)r * r)) / (2.f * (q - r)); } while (s <= z[k] && --k > -1);
        k++; v[k] = q; z[k] = s; z[k + 1] = 1e20f;
    }
    k = 0;
    for (int q = 0; q < n; q++) { while (z[k + 1] < q) k++; int r = v[k]; d[q] = (float)(q - r) * (q - r) + f[r]; }
}
static int distances(float *g, int w, int h) {
    int n = w > h ? w : h; float *f = malloc(n * sizeof(float)), *d = malloc(n * sizeof(float)), *z = malloc((n + 1) * sizeof(float)); int *v = malloc(n * sizeof(int));
    int ok = f && d && z && v;
    if (ok) {
        for (int x = 0; x < w; x++) { for (int y = 0; y < h; y++) f[y] = g[(size_t)y * w + x]; line(f, d, v, z, h); for (int y = 0; y < h; y++) g[(size_t)y * w + x] = d[y]; }
        for (int y = 0; y < h; y++) { line(g + (size_t)y * w, d, v, z, w); for (int x = 0; x < w; x++) g[(size_t)y * w + x] = sqrtf(d[x]); }
    }
    free(f); free(d); free(z); free(v); return ok;
}
// Signed distance to the edge of the letters in pixels, negative inside.
static int measure(Work *k, const uint8_t *m) {
    size_t n = (size_t)k->w * k->h; float *out = k->sd, *in = malloc(n * sizeof(float)); if (!in) return 0;
    for (size_t i = 0; i < n; i++) {
        float c = m[i] / 255.f, o = 0.5f - c;
        out[i] = c >= 0.999f ? 0 : (c <= 0.001f ? 1e8f : (o > 0 ? o * o : 0));
        in[i] = c <= 0.001f ? 0 : (c >= 0.999f ? 1e8f : (o < 0 ? o * o : 0));
    }
    int ok = distances(out, k->w, k->h) && distances(in, k->w, k->h);
    for (size_t i = 0; i < n; i++) out[i] -= in[i];
    free(in); return ok;
}

// Blows the letters up like a balloon: solves for a skin held at the outline. A straight stroke gets a perfect half circle.
static int inflate(Work *k, float *height) {
    int f = (int)ceilf(k->em / 160); if (f < 1) f = 1;
    int w = k->w / f + 2, h = k->h / f + 2; size_t n = (size_t)w * h;
    float *u = calloc(n, sizeof(float)); uint8_t *in = calloc(n, 1); if (!u || !in) { free(u); free(in); return 0; }
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) in[(size_t)y * w + x] = at(k->sd, k->w, k->h, (x - 0.5f) * f - 0.5f, (y - 0.5f) * f - 0.5f) < 0;
    for (int i = 0; i < 84; i++) for (int odd = 0; odd < 2; odd++)
        for (int y = 1; y < h - 1; y++) { float *r = u + (size_t)y * w; const uint8_t *q = in + (size_t)y * w; for (int x = 1 + ((y + odd) & 1); x < w - 1; x += 2) if (q[x]) r[x] += 1.86f * ((r[x - 1] + r[x + 1] + r[x - w] + r[x + w] + 1) * 0.25f - r[x]); }
    for (int y = 0; y < k->h; y++) for (int x = 0; x < k->w; x++) {
        size_t i = (size_t)y * k->w + x; if (k->sd[i] > 1) continue;
        float v = at(u, w, h, (x + 0.5f) / f + 0.5f, (y + 0.5f) / f + 0.5f); height[i] = sqrtf(2 * (v > 0 ? v : 0)) * f;
    }
    free(u); free(in); return blur(height, k->w, k->h, f * 0.9f + k->em * 0.005f);
}
static int normals(Work *k, const float *height, float slope) {
    int w = k->w, h = k->h; size_t n = (size_t)w * h;
    if (!k->nx) { k->nx = plane(k, n); k->ny = plane(k, n); k->nz = plane(k, n); }
    if (!k->nx || !k->ny || !k->nz) return 0;
    for (size_t i = 0; i < n; i++) k->nz[i] = 1;
    for (int y = 1; y < h - 1; y++) for (int x = 1; x < w - 1; x++) {
        size_t i = (size_t)y * w + x; if (k->sd[i] > 2) continue;
        float gx = ((height[i + 1] - height[i - 1]) * 2 + height[i + 1 - w] - height[i - 1 - w] + height[i + 1 + w] - height[i - 1 + w]) * 0.125f * slope;
        float gy = ((height[i + w] - height[i - w]) * 2 + height[i + w - 1] - height[i - w - 1] + height[i + w + 1] - height[i - w + 1]) * 0.125f * slope;
        float z = 1 / sqrtf(gx * gx + gy * gy + 1);
        k->nx[i] = -gx * z; k->ny[i] = -gy * z; k->nz[i] = z;
    }
    return 1;
}
static int bevel(Work *k, float *height, float width, float round) {
    size_t n = (size_t)k->w * k->h;
    for (size_t i = 0; i < n; i++) { float d = -k->sd[i]; height[i] = d <= 0 ? 0 : (d < width ? d : width); }
    return blur(height, k->w, k->h, round);
}

#pragma mark - Painting

static inline void over(float *p, RGB c, float a) {
    a = sat(a); float k = 1 - a;
    p[0] = c.r * a + p[0] * k; p[1] = c.g * a + p[1] * k; p[2] = c.b * a + p[2] * k; p[3] = a + p[3] * k;
}
#define EACH(K) for (int y = 0; y < (K)->h; y++) for (int x = 0; x < (K)->w; x++)
#define PX(K) float *p = (K)->out + ((size_t)y * (K)->w + x) * 4

static int castShadow(Work *k, float dx, float dy, float sigma, float strength, float grow) {
    if (strength <= 0.003f) return 1;
    int f = sigma > 5 ? 4 : (sigma > 2.5f ? 2 : 1), w = k->w / f + 1, h = k->h / f + 1; float *s = malloc((size_t)w * h * sizeof(float)); if (!s) return 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        float px = (x + 0.5f) * f - 0.5f - dx, py = (y + 0.5f) * f - 0.5f - dy;
        s[(size_t)y * w + x] = px < 0 || py < 0 || px > k->w - 1 || py > k->h - 1 ? 0 : sat(0.5f - (at(k->sd, k->w, k->h, px, py) - grow) / f);
    }
    int ok = blur(s, w, h, sigma / f);
    EACH(k) { PX(k); float a = at(s, w, h, (x + 0.5f) / f - 0.5f, (y + 0.5f) / f - 0.5f); if (a > 0.002f) over(p, kBlack, a * strength); }
    free(s); return ok;
}

// Solid sides: every pixel looks back along the direction of the depth until it meets the letter.
static int extrude(Work *k, float length, float grow, RGB lit, RGB dark, float fade) {
    if (length < 0.5f) return 1;
    size_t n = (size_t)k->w * k->h;
    if (!k->soft) { k->soft = plane(k, n); if (!k->soft) return 0; memcpy(k->soft, k->sd, n * sizeof(float)); if (!blur(k->soft, k->w, k->h, 1 + k->em * 0.004f)) return 0; }
    float dx = -k->lx, dy = -k->ly;
    int pad = (int)(length + grow) + 2, x0 = k->x0 - pad, x1 = k->x1 + pad, y0 = k->y0 - pad, y1 = k->y1 + pad;
    if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 > k->w - 1) x1 = k->w - 1; if (y1 > k->h - 1) y1 = k->h - 1;
    for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
        if (k->sd[(size_t)y * k->w + x] - grow < -1) continue;   // the face covers it
        float t = 0, best = 0, where = 0; int hit = 0;
        while (t <= length) {
            float qx = x - dx * t, qy = y - dy * t; if (qx < 0 || qy < 0 || qx > k->w - 1 || qy > k->h - 1) break;
            float d = at(k->sd, k->w, k->h, qx, qy) - grow, c = sat(0.5f - d);
            if (c > best) { best = c; if (!hit) where = t; if (c > 0.5f) hit = 1; if (c > 0.98f) break; }
            t += d > 1.7f ? d - 1 : 0.6f;
        }
        if (best < 0.004f) continue;
        float qx = x - dx * where, qy = y - dy * where;
        float gx = at(k->soft, k->w, k->h, qx + 1.5f, qy) - at(k->soft, k->w, k->h, qx - 1.5f, qy), gy = at(k->soft, k->w, k->h, qx, qy + 1.5f) - at(k->soft, k->w, k->h, qx, qy - 1.5f);
        float g = sqrtf(gx * gx + gy * gy) + 1e-4f;
        // Lit a little from the side, so walls facing down and walls facing across tell apart.
        float side = (gx * (k->lx * 0.55f - k->ly * 0.83f) + gy * (k->ly * 0.55f + k->lx * 0.83f)) / g;
        PX(k); over(p, mul(mix(dark, lit, side * 0.5f + 0.5f), 1 - fade * where / length), best);
    }
    return 1;
}

static inline float diffuse(const Work *k, size_t i) { return k->nx[i] * k->vx + k->ny[i] * k->vy + k->nz[i] * k->vz; }
static inline float shine(const Work *k, size_t i, float power) { return powf(sat(k->nx[i] * k->hx + k->ny[i] * k->hy + k->nz[i] * k->hz), power); }
static inline float away(const Work *k, size_t i) { return -(k->nx[i] * k->lx + k->ny[i] * k->ly); }   // -1 faces the light, 1 turns from it

#define STOPS(...) (const Stop[]){__VA_ARGS__}, (int)(sizeof((const Stop[]){__VA_ARGS__}) / sizeof(Stop))

float NLLookReach(const NLLookOptions *o) {
    float d = clamp(o->depth, 0, 3);
    switch (o->look) {
        case NLLookBlock: return 0.17f * d; case NLLookArcade: return 0.09f * d; case NLLookComic: return 0.10f * d + 0.045f;
        case NLLookPaper: return 0.125f * d; case NLLookGold: return 0.035f * d; case NLLookWood: case NLLookMarble: case NLLookLava: case NLLookIce: return 0.03f * d;
        default: return 0;
    }
}
float NLLookMargin(const NLLookOptions *o) {
    if (o->look == NLLookNeon) return 0.62f * clamp(0.5f + 0.5f * o->depth, 0.5f, 1.6f);
    if (o->look == NLLookLava) return 0.36f + NLLookReach(o);
    if (o->look == NLLookCarved) return 0.06f;
    return 0.04f + NLLookReach(o) + (o->shadow > 0.003f ? 0.34f : 0);
}

int NLLookDraw(const uint8_t *mask, int w, int h, float em, const NLLookOptions *o, uint8_t *rgba) {
    size_t n = (size_t)w * h; memset(rgba, 0, n * 4);
    if (w < 4 || h < 4 || em < 2) return 1;
    Work work = {.w = w, .h = h, .em = em, .x0 = w, .y0 = h, .x1 = -1, .y1 = -1}, *k = &work;
    EACH(k) if (mask[(size_t)y * w + x] > 127) { if (x < k->x0) k->x0 = x; if (x > k->x1) k->x1 = x; if (y < k->y0) k->y0 = y; if (y > k->y1) k->y1 = y; }
    if (k->x1 < 0) return 1;
    float turn = o->light * (float)M_PI / 180, depth = clamp(o->depth, 0, 3);
    k->lx = sinf(turn); k->ly = -cosf(turn);
    { float a = 0.76f, z = 0.65f; k->vx = k->lx * a; k->vy = k->ly * a; k->vz = z; float hz = z + 1, q = 1 / sqrtf(a * a + hz * hz); k->hx = k->vx * q; k->hy = k->vy * q; k->hz = hz * q; }
    RGB A = rgb(o->a), B = rgb(o->b);
    float *height = NULL; int ok = (k->sd = plane(k, n)) && (k->out = plane(k, n * 4)) && measure(k, mask);
    float dx = -k->lx, dy = -k->ly, dark = sat(o->shadow), px = em / 100, tall = (float)(k->y1 - k->y0 + 1);
    float solid = NLLookReach(o) * em;
#define SHADE_READY(KIND, SLOPE) (ok = ok && (height = plane(k, n)) && (KIND) && normals(k, height, SLOPE)); if (height) drop(k, height); height = NULL
#define SHADOW(OFF, SIZE, K) ok = ok && castShadow(k, dx * (solid + em * (OFF)), dy * (solid + em * (OFF)), em * (SIZE), dark * (K), 0)
#define FACE EACH(k) { size_t i = (size_t)y * w + x; float m = mask[i] / 255.f; if (m <= 0) continue; PX(k); float u = x / em, v = y / em, in = -k->sd[i] / em; (void)u; (void)v; (void)in;
#define DONE }
    if (ok) switch (o->look) {
        case NLLookBlock: {
            SHADOW(0.08f, 0.09f, 1);
            ok = ok && extrude(k, solid, 0, shade(mix(B, rgb(0xFFB02E), 0.35f), 0.1f), shade(B, -0.62f), 0.25f);
            FACE over(p, mix(mix(A, kWhite, 0.7f), A, (y - k->y0) / tall), m); DONE break;
        }
        case NLLookArcade: {
            RGB deep = mix(rgb(0x1E0F4F), mul(A, 0.3f), 0.35f);
            SHADOW(0.05f, 0.08f, 1);
            ok = ok && extrude(k, solid, 0, mix(deep, A, 0.55f), deep, 0.2f);
            FACE
                float t = (y - k->y0) / tall; RGB c = mix(A, B, step_(0, 1, t));
                for (int s = 0; s < 6; s++) { float centre = 0.46f + 0.095f * s, half = 0.006f + 0.0045f * s, soft = 0.7f / tall; c = mix(c, deep, sat((half - fabsf(t - centre)) / soft + 0.5f)); }
                c = mix(c, kWhite, 0.85f * sat((0.018f - in) * em + 0.5f)); over(p, c, m);
            DONE break;
        }
        case NLLookComic: {
            float ink = 0.036f * em; RGB black = rgb(0x15131A);
            ok = ok && extrude(k, solid - ink, ink, black, black, 0) && extrude(k, solid - ink * 1.2f, 0, B, shade(B, -0.4f), 0);
            EACH(k) { float c = sat(0.5f - (k->sd[(size_t)y * w + x] - ink)); if (c > 0) { PX(k); over(p, black, c); } }
            FACE
                float t = (y - k->y0) / tall, cell = 0.062f, a = (u + v) / cell * 0.7071f, b = (u - v) / cell * 0.7071f;
                float fx = a - floorf(a) - 0.5f, fy = b - floorf(b) - 0.5f, r = 0.52f * step_(0.35f, 1.15f, t);
                RGB c = mix(A, mix(A, B, 0.62f), sat((r - sqrtf(fx * fx + fy * fy)) * cell * em + 0.5f) * (r > 0.03f));
                float gleam = sat((in - 0.022f) * em + 0.5f) * sat((0.046f - in) * em + 0.5f) * step_(0.35f, 0.75f, -((at(k->sd, w, h, x + 2, y) - at(k->sd, w, h, x - 2, y)) * -k->lx + (at(k->sd, w, h, x, y + 2) - at(k->sd, w, h, x, y - 2)) * -k->ly) / 4);
                over(p, mix(c, kWhite, gleam * 0.95f), m);
            DONE break;
        }
        case NLLookPaper: {
            int plain = o->a == kLooks[NLLookPaper].a && o->b == kLooks[NLLookPaper].b; RGB set[5] = {A, rgb(0xF4A261), rgb(0xE9C46A), rgb(0x2A9D8F), B};
            for (int s = 4; s >= 0; s--) {
                RGB c = plain ? set[s] : mix(A, B, s / 4.f); float off = solid * s / 4.3f, grow = s * em * 0.0065f, drop_ = em * 0.017f, soft = em * 0.035f;
                EACH(k) {
                    float qx = x - dx * off, qy = y - dy * off, d = at(k->sd, w, h, qx, qy) - grow; if (d > soft * 2) continue; PX(k);
                    float s1 = at(k->sd, w, h, qx - dx * drop_, qy - dy * drop_) - grow; over(p, kBlack, (1 - step_(-soft * 0.5f, soft, s1)) * dark * 0.95f);
                    over(p, mul(c, 1 + 0.05f * (noise(x / em * 90, y / em * 90) - 0.5f)), sat(0.5f - d));
                }
            }
            break;
        }
        case NLLookBalloon: {
            SHADOW(0.12f, 0.085f, 0.9f); SHADE_READY(inflate(k, height), 0.55f + 0.6f * depth);
            if (ok) { FACE
                float d = diffuse(k, i), s = away(k, i); RGB c = shade(A, clamp((d - 0.52f) * 1.75f, -1, 0.75f));
                c = mix(c, mix(A, kWhite, 0.62f), 0.6f * sat(s) * sat(s)); c = mix(c, kWhite, 0.95f * sat((shine(k, i, 90) - 0.25f) * 2.4f)); over(p, c, m);
            DONE } break;
        }
        case NLLookJelly: {
            SHADOW(0.09f, 0.07f, 0.7f); SHADE_READY(inflate(k, height), 0.5f + 0.5f * depth);
            if (ok) { FACE
                float s = away(k, i) * 0.5f + 0.5f, rim = powf(1 - k->nz[i], 1.5f); RGB lit = {sat(A.r * 1.15f + 0.22f), sat(A.g * 1.15f + 0.12f), sat(A.b * 1.15f + 0.10f)}, c = s < 0.5f ? mix(mul(A, 0.50f), A, s * 2) : mix(A, lit, s * 2 - 1);
                c = mix(c, mul(A, 0.38f), rim * 0.6f * (1 - s)); c = mix(c, kWhite, 0.45f * powf(sat(away(k, i)), 5));
                float hi = sat((shine(k, i, 60) - 0.32f) * 5); over(p, mix(c, kWhite, hi * 0.95f), m * mixf(0.84f, 0.98f, fmaxf(rim, hi)));
            DONE } break;
        }
        case NLLookCandy: {
            SHADOW(0.1f, 0.075f, 0.9f); SHADE_READY(inflate(k, height), 0.5f + 0.5f * depth);
            if (ok) { FACE
                float q = (u + v * 0.9f + k->nx[i] * 0.05f + k->ny[i] * 0.05f) / 0.27f, f = fabsf(q - floorf(q) - 0.5f), edge = 0.27f * em * 0.74f;
                float thin = fabsf(q + 0.5f - floorf(q + 0.5f) - 0.5f); RGB c = mix(B, A, sat((0.245f - f) * edge + 0.5f)); c = mix(c, A, sat((0.035f - thin) * edge + 0.5f));
                float d = diffuse(k, i); c = d < 0.62f ? mul3(c, mix(kWhite, rgb(0x9A6A8C), sat((0.62f - d) * 0.95f))) : mix(c, kWhite, (d - 0.62f) * 0.35f);
                over(p, mix(c, kWhite, 0.95f * sat((shine(k, i, 80) - 0.28f) * 2.6f)), m);
            DONE } break;
        }
        case NLLookClay: {
            SHADOW(0.11f, 0.07f, 0.85f); SHADE_READY(inflate(k, height), 0.28f + 0.36f * depth);
            if (ok) { FACE
                float grain = fbm(u * 46, v * 46, 3) - 0.5f, dent = fbm(u * 7, v * 7, 2) - 0.5f, d = diffuse(k, i) + grain * 0.10f + dent * 0.12f;
                RGB c = shade(A, clamp((d - 0.62f) * 1.7f, -0.95f, 0.8f)); over(p, mix(c, mix(A, kWhite, 0.5f), 0.22f * sat(away(k, i))), m);
            DONE } break;
        }
        case NLLookChrome: {
            SHADOW(0.09f, 0.07f, 1); SHADE_READY(inflate(k, height), 0.5f + 0.55f * depth);
            if (ok) { FACE
                float e = -(k->nx[i] * k->lx * 0.42f + k->ny[i] * k->ly) / sqrtf(0.176f * k->lx * k->lx + k->ly * k->ly + 0.02f) + 0.09f * sinf(u * 3.2f + k->nx[i] * 3);
                RGB c = ramp(STOPS({-1, kWhite}, {-0.62f, rgb(0xDFE9F7)}, {-0.36f, rgb(0x6F86AD)}, {-0.12f, rgb(0xE9F2FF)}, {0.02f, kWhite}, {0.07f, rgb(0x20263B)}, {0.24f, rgb(0x46557F)}, {0.45f, rgb(0xB9A7E6)}, {0.74f, rgb(0xF3D7EC)}, {1, rgb(0x5A6FA8)}), e);
                RGB tint = mul(A, 1 / fmaxf(0.2f, fmaxf(A.r, fmaxf(A.g, A.b)))); over(p, mix(mul3(c, tint), kWhite, sat((shine(k, i, 120) - 0.2f) * 2)), m);
            DONE } break;
        }
        case NLLookGold: {
            SHADOW(0.05f, 0.06f, 1); ok = ok && extrude(k, solid, 0, mul(A, 0.72f), mul(A, 0.26f), 0.2f); SHADE_READY(bevel(k, height, em * 0.052f, em * 0.0065f), 0.45f + 0.65f * depth);
            RGB cream = rgb(0xFFF6D2);
            if (ok) { FACE
                float d = diffuse(k, i), flat = sat((in - 0.045f) / 0.012f), q = (v * 1.15f - u * 0.4f + 0.16f * sinf(u * 2.6f)); q -= floorf(q);
                RGB edge = ramp(STOPS({-0.5f, mul(A, 0.2f)}, {0.0f, mul(A, 0.5f)}, {0.42f, mul(A, 0.88f)}, {0.7f, mix(A, cream, 0.55f)}, {1, mix(A, cream, 0.95f)}), d);
                RGB face = ramp(STOPS({0, mul(A, 0.92f)}, {0.28f, mix(A, cream, 0.6f)}, {0.42f, A}, {0.72f, mul(A, 0.74f)}, {1, mul(A, 0.92f)}), q); over(p, mix(edge, face, flat * 0.85f), m);
            DONE } break;
        }
        case NLLookRose: {
            SHADOW(0.08f, 0.065f, 0.95f); SHADE_READY(inflate(k, height), 0.45f + 0.5f * depth); RGB cream = rgb(0xFFF1EA), rose = {0.80f, 0.55f, 0.56f};
            if (ok) { FACE
                float e = away(k, i) + 0.07f * sinf(u * 2.4f); RGB c = ramp(STOPS({-1, mix(A, cream, 0.95f)}, {-0.55f, mix(A, cream, 0.6f)}, {-0.2f, A}, {0.0f, mix(A, cream, 0.35f)}, {0.12f, mul3(A, rose)}, {0.42f, mul3(A, mix(rose, kWhite, 0.18f))}, {0.7f, mix(A, cream, 0.3f)}, {1, mul3(A, rose)}), e);
                over(p, mix(c, kWhite, 0.9f * sat((shine(k, i, 70) - 0.3f) * 2)), m);
            DONE } break;
        }
        case NLLookHologram: {
            SHADOW(0.08f, 0.065f, 0.85f); SHADE_READY(bevel(k, height, em * 0.06f, em * 0.011f), 0.4f + 0.6f * depth);
            if (ok) { FACE
                float q = u * 0.55f + v * 0.75f + away(k, i) * 0.42f + 0.34f * fbm(u * 2.2f, v * 2.2f, 3); q = (q - floorf(q)) * 6;
                RGB c = {0.62f + 0.38f * sat(fabsf(q - 3) - 1), 0.62f + 0.38f * sat(2 - fabsf(q - 2)), 0.62f + 0.38f * sat(2 - fabsf(q - 4))};
                float d = diffuse(k, i), foil = fbm(u * 30, v * 4, 2); c = mul(c, 0.72f + 0.42f * d + 0.10f * (foil - 0.5f)); c = mix(c, kWhite, 0.55f * step_(0.72f, 0.98f, d)); c = mix(c, rgb(0x5B4C9A), 0.5f * sat((0.45f - d) * 1.4f));
                over(p, mul3(c, A), m);
            DONE } break;
        }
        case NLLookCarbon: {
            SHADOW(0.07f, 0.06f, 1); SHADE_READY(bevel(k, height, em * 0.036f, em * 0.006f), 0.4f + 0.7f * depth);
            if (ok) { FACE
                float cell = 0.042f, cx = u / cell, cy = v / cell; int ix = (int)floorf(cx), iy = (int)floorf(cy); float fx = cx - ix - 0.5f, fy = cy - iy - 0.5f; int up = (((ix + iy) % 4) + 4) % 4 < 2;
                float thread = up ? 1 - 2.6f * fx * fx : 1 - 2.6f * fy * fy, tone = (up ? 0.95f : 0.45f) * thread, gloss = powf(sat(1 - fabsf((v - k->y0 / em) * 0.9f - (u - k->x0 / em) * 0.32f - 0.12f) * 3.2f), 2);
                RGB c = mix(mul(B, 0.55f), mix(B, kWhite, 0.36f), sat(tone * (0.45f + 0.55f * gloss)));
                float d = diffuse(k, i), wall = sat((0.034f - in) / 0.010f); RGB metal = ramp(STOPS({-0.3f, mul(A, 0.16f)}, {0.2f, mul(A, 0.42f)}, {0.55f, mul(A, 0.8f)}, {0.85f, mix(A, kWhite, 0.7f)}, {1, kWhite}), d);
                over(p, mix(c, metal, wall), m);
            DONE } break;
        }
        case NLLookGlass: {
            SHADOW(0.085f, 0.07f, 0.75f); SHADE_READY(inflate(k, height), 0.4f + 0.5f * depth);
            if (ok) { FACE   // the shadow must not show through clear glass
                float s = away(k, i), rim = powf(1 - k->nz[i], 1.15f); p[3] *= 1 - 0.72f * m; p[0] *= 1 - 0.72f * m; p[1] *= 1 - 0.72f * m; p[2] *= 1 - 0.72f * m;
                over(p, A, m * 0.27f); over(p, mix(A, kWhite, 0.8f), m * sat(rim * 1.5f) * sat(0.42f - s * 0.75f)); over(p, rgb(0x10183A), m * rim * sat(s) * 0.5f);
                over(p, mix(A, kWhite, 0.75f), m * 0.5f * powf(sat(s * 1.15f), 3) * sat(k->nz[i] * 1.6f)); over(p, kWhite, m * 0.7f * sat((0.016f - in) * em * 0.6f + 0.3f)); over(p, kWhite, m * 0.96f * sat((shine(k, i, 90) - 0.3f) * 2.4f));
            DONE } break;
        }
        case NLLookIce: {
            SHADOW(0.06f, 0.06f, 0.75f); ok = ok && extrude(k, solid, 0, shade(A, 0.35f), shade(A, -0.55f), 0.1f); SHADE_READY(bevel(k, height, em * 0.075f, em * 0.006f), 0.5f + 0.55f * depth);
            if (ok) { FACE
                float s = 6.2f, gx = u * s, gy = v * s, d1 = 9, d2 = 9; int cx = 0, cy = 0;
                for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) { int ix = (int)floorf(gx) + a, iy = (int)floorf(gy) + b; float ex = ix + hash2(ix, iy) - gx, ey = iy + hash2(ix + 71, iy + 13) - gy, d = ex * ex + ey * ey; if (d < d1) { d2 = d1; d1 = d; cx = ix; cy = iy; } else if (d < d2) d2 = d; }
                float crack = sqrtf(d2) - sqrtf(d1), tx = (hash2(cx + 5, cy) - 0.5f) * 1.25f, ty = (hash2(cx, cy + 5) - 0.5f) * 1.25f;
                float d = diffuse(k, i) + (tx * k->vx + ty * k->vy) * (0.35f + 0.65f * k->nz[i]); RGB c = shade(A, clamp((d - 0.55f) * 1.5f, -0.75f, 1)); c = mix(c, kWhite, 0.55f * step_(0.80f, 1.15f, d));
                c = mix(c, kWhite, 0.75f * (1 - step_(0.0f, 0.085f, crack))); c = mix(c, kWhite, 0.7f * (1 - step_(0.004f, 0.034f, in)) * (0.6f + 0.4f * fbm(u * 40, v * 40, 2))); over(p, c, m * 0.95f);
            DONE } break;
        }
        case NLLookNeon: {
            float size = clamp(0.5f + 0.5f * depth, 0.5f, 1.6f), edge = em * 0.1f; SHADE_READY(inflate(k, height), 1);
            if (ok) {
                float widest = 1; for (size_t i = 0; i < n; i++) if (-k->sd[i] > widest) widest = -k->sd[i];
                EACH(k) {
                    float d = k->sd[(size_t)y * w + x] / em; if (d < -0.02f) continue; if (d < 0) d = 0; PX(k);
                    float border = fminf(fminf(x, w - 1 - x), fminf(y, h - 1 - y)) / edge, g = 0.80f * expf(-d / (0.045f * size)) + 0.52f * expf(-d / (0.17f * size)) - 0.02f;
                    over(p, mix(A, kWhite, 0.25f * expf(-d / 0.012f)), sat(g) * step_(0, 1, border));
                }
                FACE float t = sat(-k->sd[i] / fminf(widest, em * 0.075f)); RGB c = ramp(STOPS({0, mix(mul(A, 0.85f), kBlack, 0.08f)}, {0.35f, mix(A, kWhite, 0.3f)}, {0.72f, mix(A, kWhite, 0.85f)}, {1, kWhite}), t);
                    over(p, mix(c, kWhite, sat((shine(k, i, 70) - 0.3f) * 1.6f)), m); DONE
            } break;
        }
        case NLLookLava: {
            SHADOW(0.05f, 0.06f, 0.9f); ok = ok && extrude(k, solid, 0, mix(B, A, 0.35f), mul(B, 0.5f), 0.2f); SHADE_READY(bevel(k, height, em * 0.05f, em * 0.009f), 0.5f + 0.6f * depth); RGB hot = rgb(0xFFE28A);
            if (ok) {
                EACH(k) { float d = k->sd[(size_t)y * w + x] / em; if (d < 0) continue; PX(k); float border = fminf(fminf(x, w - 1 - x), fminf(y, h - 1 - y)) / (em * 0.08f); over(p, A, (0.42f * expf(-d / 0.075f) - 0.01f) * step_(0, 1, border)); }
                FACE
                    float wx = u + 0.12f * fbm(u * 5, v * 5, 3), wy = v + 0.12f * fbm(u * 5 + 31, v * 5 + 7, 3), r1 = fabsf(fbm(wx * 5.2f, wy * 5.2f, 3) - 0.5f), r2 = fabsf(fbm(wx * 11 + 40, wy * 11, 2) - 0.5f);
                    float heat = sat(1 - r1 / 0.050f) + 0.55f * sat(1 - r2 / 0.028f), glow = sat(1 - r1 / 0.16f), bump = fbm(u * 26, v * 26, 3) - 0.5f, d = diffuse(k, i) + bump * 0.9f;
                    RGB c = shade(B, clamp((d - 0.35f) * 0.9f, -0.8f, 0.42f)); c = mix(c, mul(A, 0.75f), glow * glow * 0.75f); c = mix(c, A, sat(heat * 1.2f)); c = mix(c, hot, step_(0.45f, 1.05f, heat)); c = mix(c, A, 0.55f * (1 - step_(0, 0.022f, in))); over(p, c, m);
                DONE
            } break;
        }
        case NLLookMarble: {
            SHADOW(0.05f, 0.06f, 0.95f); ok = ok && extrude(k, solid, 0, mul(A, 0.82f), mul(mix(A, B, 0.4f), 0.55f), 0.15f); SHADE_READY(bevel(k, height, em * 0.042f, em * 0.007f), 0.4f + 0.55f * depth);
            if (ok) { FACE
                float wx = u + 0.55f * fbm(u * 1.9f, v * 1.9f, 4), wy = v + 0.55f * fbm(u * 1.9f + 11, v * 1.9f + 3, 4), r1 = fabsf(fbm(wx * 2.1f, wy * 2.1f, 4) - 0.5f), r2 = fabsf(fbm(wx * 4.6f + 9, wy * 4.6f, 3) - 0.5f);
                float vein = 0.85f * powf(sat(1 - r1 / 0.075f), 1.6f) + 0.45f * powf(sat(1 - r2 / 0.05f), 2), cloud = fbm(u * 1.6f + 5, v * 1.6f, 3), d = diffuse(k, i);
                RGB c = mix(A, B, sat(vein * 0.8f + (cloud - 0.45f) * 0.35f)); c = d < 0.65f ? mul3(c, mix(kWhite, rgb(0x5E6078), sat((0.65f - d) * 1.25f))) : mix(c, kWhite, sat((d - 0.65f) * 1.6f)); over(p, c, m);
            DONE } break;
        }
        case NLLookWood: {
            SHADOW(0.05f, 0.06f, 1); ok = ok && extrude(k, solid, 0, mix(B, A, 0.35f), mul(B, 0.55f), 0.15f); SHADE_READY(bevel(k, height, em * 0.05f, em * 0.012f), 0.4f + 0.55f * depth);
            if (ok) { FACE
                float warp = fbm(u * 1.1f, v * 2.6f, 3), ring = (v * 1.0f + warp * 0.62f) * 11, r = ring - floorf(ring), late = powf(r, 2.4f), fine = fbm(u * 9, v * 120, 3), pore = step_(0.70f, 0.80f, fbm(u * 7 + 20, v * 95, 2));
                float d = diffuse(k, i); RGB c = mix(A, B, sat(0.72f * late * (1 - step_(0.93f, 1, r)) + 0.34f * (fine - 0.4f) + 0.35f * pore)); c = d < 0.65f ? mul(c, 1 - sat((0.65f - d) * 0.95f)) : mix(c, mix(A, kWhite, 0.7f), sat((d - 0.65f) * 1.25f)); over(p, c, m);
            DONE } break;
        }
        case NLLookCarved: {
            float len = em * 0.05f * (0.3f + 0.7f * depth), soft = em * 0.045f * (0.3f + 0.7f * depth), lip = fmaxf(1, em * 0.010f); int plain = o->a == kLooks[NLLookCarved].a;
            EACH(k) {
                size_t i = (size_t)y * w + x; float m = mask[i] / 255.f, d = k->sd[i]; if (d > lip * 4) continue; PX(k);
                float beyond = sat(0.5f - (at(k->sd, w, h, x + k->lx * lip * 1.6f, y + k->ly * lip * 1.6f) - lip * 0.4f));
                if (m < 1) over(p, kWhite, (1 - m) * beyond * 0.62f);
                if (m <= 0) continue;
                over(p, A, m * (plain ? 0.30f : 0.80f));
                float cast = at(k->sd, w, h, x + k->lx * len, y + k->ly * len); over(p, kBlack, m * (0.35f + 0.55f * dark) * step_(-soft, soft * 0.9f, cast)); over(p, kBlack, m * 0.30f * (1 - step_(0, em * 0.022f, -d)));
                float floor_ = sat(0.5f - (at(k->sd, w, h, x + k->lx * lip, y + k->ly * lip))) * (1 - sat(0.5f - at(k->sd, w, h, x - k->lx * lip * 1.4f, y - k->ly * lip * 1.4f))); over(p, kWhite, m * floor_ * 0.38f);
            }
            break;
        }
        default: break;
    }
    if (ok) for (size_t i = 0; i < n; i++) { const float *p = k->out + i * 4; float a = sat(p[3]); for (int c = 0; c < 3; c++) rgba[i * 4 + c] = (uint8_t)(clamp(p[c], 0, a) * 255 + 0.5f); rgba[i * 4 + 3] = (uint8_t)(a * 255 + 0.5f); }
    (void)px;
    while (k->count) free(k->owned[--k->count]);
    return ok;
}
