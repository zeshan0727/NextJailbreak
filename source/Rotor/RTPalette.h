// Finds two lively colors and a page color in a small picture of the wallpaper. Plain C, so it can be tried anywhere.
#include <math.h>
#include <string.h>
typedef struct { double r, g, b; } RTShade;
typedef struct { RTShade top, low, back; int gray, light; } RTPalette;

static void RTHSV(double r, double g, double b, double *h, double *s, double *v) {
    double m = fmax(r, fmax(g, b)), n = fmin(r, fmin(g, b)), d = m - n; *v = m; *s = m > 0 ? d / m : 0; double a = d < 1e-6 ? 0 : m == r ? fmod((g - b) / d + 6, 6) : m == g ? (b - r) / d + 2 : (r - g) / d + 4; *h = a * 60;
}
static RTShade RTOfHSV(double h, double s, double v) {
    h = fmod(fmod(h, 360) + 360, 360) / 60; int i = (int)h; double f = h - i, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f)); switch (i) { case 0: return (RTShade){ v, t, p }; case 1: return (RTShade){ q, v, p }; case 2: return (RTShade){ p, v, t }; case 3: return (RTShade){ p, q, v }; case 4: return (RTShade){ t, p, v }; default: return (RTShade){ v, p, q }; }
}
static double RTKeep(double v, double low, double high) { return v < low ? low : v > high ? high : v; }
static double RTTurn(double a, double b) { double d = fabs(a - b); return d > 180 ? 360 - d : d; }

static RTPalette RTFindPalette(const unsigned char *rgba, int count) {
    enum { N = 24 }; double weight[N] = {0}, sx[N] = {0}, sy[N] = {0}, ss[N] = {0}, sv[N] = {0}, all = 0, light = 0; int i;
    for (i = 0; i < count; i++) {
        double r = rgba[i * 4] / 255., g = rgba[i * 4 + 1] / 255., b = rgba[i * 4 + 2] / 255., h, s, v; light += .3 * r + .59 * g + .11 * b; RTHSV(r, g, b, &h, &s, &v); if (s < .16 || v < .14) continue;
        double w = s * sqrt(v); int k = (int)(h / (360. / N)) % N; weight[k] += w; sx[k] += w * cos(h * M_PI / 180); sy[k] += w * sin(h * M_PI / 180); ss[k] += w * s; sv[k] += w * v; all += w;
    }
    RTPalette p; memset(&p, 0, sizeof p); light /= count > 0 ? count : 1; p.light = light > .66; p.gray = all < .035 * count;
    if (p.gray) { p.top = p.light ? RTOfHSV(215, .42, .80) : RTOfHSV(215, .30, .78); p.low = RTOfHSV(255, .34, .66); p.back = p.light ? RTOfHSV(215, .03, .97) : RTOfHSV(215, .30, .09); return p; }
    double smooth[N]; for (i = 0; i < N; i++) smooth[i] = weight[i] + .5 * (weight[(i + 1) % N] + weight[(i + N - 1) % N]); int first = 0, second = -1; for (i = 1; i < N; i++) if (smooth[i] > smooth[first]) first = i;
    double hue[2] = {0}, sat[2] = {0}, val[2] = {0}; for (i = 0; i < N; i++) { int d = abs(i - first); if (d > N / 2) d = N - d; if (d >= 3 && smooth[i] > .1 * smooth[first] && (second < 0 || smooth[i] > smooth[second])) second = i; }
    for (int c = 0; c < 2; c++) {
        int k = c ? second : first; if (k < 0) { hue[1] = hue[0] + 38; sat[1] = sat[0]; val[1] = val[0] * .92; break; }      // one color only: its neighbor on the color wheel
        double w = 0, x = 0, y = 0, a = 0, b = 0; for (int d = -1; d <= 1; d++) { int j = (k + d + N) % N; double f = d ? .5 : 1; w += f * weight[j]; x += f * sx[j]; y += f * sy[j]; a += f * ss[j]; b += f * sv[j]; } hue[c] = atan2(y, x) * 180 / M_PI; sat[c] = a / w; val[c] = b / w;
    }
    if (second >= 0 && RTTurn(hue[0], hue[1]) < 25) hue[1] = hue[0] + 32;
    double low = p.light ? .38 : .5, high = p.light ? .72 : .82, dark = p.light ? .84 : .70, bright = p.light ? .98 : .94;
    p.top = RTOfHSV(hue[0], RTKeep(sat[0] * 1.15, low, high), RTKeep(val[0] * 1.2, dark, bright)); p.low = RTOfHSV(hue[1], RTKeep(sat[1] * 1.15, low, high), RTKeep(val[1] * 1.15, dark - .04, bright)); p.back = p.light ? RTOfHSV(hue[0], .045, .985) : RTOfHSV(hue[0], .55, .10); return p;
}
