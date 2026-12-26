#include "NALPile.h"
#include <math.h>
#define SIDE 10.0
#define GAP 5.0

// The ceiling is as hard as the floor: nothing may rest above it.
void NALPileStep(NALBall *b, int n, double width, double floor_, double ceiling) {
    for (int i = 0; i < n; i++) {
        if (b[i].held) { b[i].px = b[i].x; b[i].py = b[i].y; continue; }
        double vx = (b[i].x - b[i].px) * 0.97, vy = (b[i].y - b[i].py) * 0.985;
        b[i].px = b[i].x; b[i].py = b[i].y; b[i].x += vx; b[i].y += vy + 0.55;
    }
    for (int k = 0; k < 14; k++) {
        for (int i = 0; i < n; i++) for (int j = i + 1; j < n; j++) {
            double dx = b[j].x - b[i].x, dy = b[j].y - b[i].y, m = b[i].r + b[j].r + GAP, d = sqrt(dx * dx + dy * dy);
            if (d < 0.01) { d = 0.01; dx = 0.01; }
            if (d >= m) continue;
            double wi = b[i].held ? 0 : 1 / (b[i].r * b[i].r), wj = b[j].held ? 0 : 1 / (b[j].r * b[j].r), w = wi + wj, f = (m - d) / d;
            if (w <= 0) continue;
            b[i].x -= dx * f * wi / w; b[i].y -= dy * f * wi / w; b[j].x += dx * f * wj / w; b[j].y += dy * f * wj / w;
        }
        for (int i = 0; i < n; i++) {
            double lo = b[i].r + SIDE, hi = width - b[i].r - SIDE;
            b[i].x = b[i].x < lo ? lo : b[i].x > hi ? hi : b[i].x;
            if (b[i].y < ceiling + b[i].r) b[i].y = ceiling + b[i].r;
            if (b[i].y > floor_ - b[i].r) b[i].y = floor_ - b[i].r;
        }
    }
}
double NALPileFastest(const NALBall *b, int n) { double v = 0; for (int i = 0; i < n; i++) { double s = hypot(b[i].x - b[i].px, b[i].y - b[i].py); if (s > v) v = s; } return v; }
double NALPileOverlap(const NALBall *b, int n) {
    double worst = 0;
    for (int i = 0; i < n; i++) for (int j = i + 1; j < n; j++) { double o = b[i].r + b[j].r - hypot(b[j].x - b[i].x, b[j].y - b[i].y); if (o > worst) worst = o; }
    return worst;
}
// Drops the pile a few different ways and keeps the size at which every one stays under the ceiling.
double NALPileScale(const double *shape, int n, double width, double height) {
    if (n < 1) return 1;
    if (n > 16) n = 16;
    double area = 0;
    for (int i = 0; i < n; i++) area += M_PI * shape[i] * shape[i];
    double k = sqrt(width * (height > 40 ? height : 40) * 0.74 / area);
    double cap = (height - 4) / (2 * shape[0]);
    if (k > cap) k = cap;
    if (k > 1) k = 1;
    for (; k > 0.3; k *= 0.96) {
        int fits = 1;
        for (int way = 0; way < 4 && fits; way++) {
            NALBall b[16];
            for (int i = 0; i < n; i++) {
                int at = way == 1 ? n - 1 - i : way == 3 ? (i * 5 + 2) % n : i;   // other orders fall differently
                double x = 60 + fmod(at * (157.0 + 31 * way) + 40 + 53 * way, width > 180 ? width - 120 : 60), y = height * 0.6 - 130.0 * at;
                b[i] = (NALBall){x, y, x, y, floor(shape[i] * k), 0};
            }
            for (int s = 0; s < 700; s++) { NALPileStep(b, n, width, height, -1e6); if (s > 80 && NALPileFastest(b, n) < 0.05) break; }
            for (int i = 0; i < n; i++) if (b[i].y - b[i].r < 3) fits = 0;
        }
        if (fits) return k;
    }
    return 0.3;
}
