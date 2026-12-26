// The pebble pile in plain C, so it can be tested on its own.
#pragma once
typedef struct { double x, y, px, py, r; int held; } NALBall;
void NALPileStep(NALBall *b, int n, double width, double floor, double ceiling);
double NALPileFastest(const NALBall *b, int n);
double NALPileOverlap(const NALBall *b, int n);                              // deepest overlap, in points
double NALPileScale(const double *shape, int n, double width, double height); // the largest size that always fits
