#!/usr/bin/env python3
"""Checks that icons, app names and section names on the rings never touch, at any turn. Reads the numbers from RTDial.m."""
import math, pathlib, re
src = (pathlib.Path(__file__).resolve().parent.parent / "RTDial.m").read_text()
rows = [[float(x) for x in r.split(",")] for r in re.findall(r"\{ ([\d., ]+) \}", re.search(r"kShapes\[4\] = (.+);", src)[1])]; HUB = float(re.search(r"kHub = (\d+)", src)[1])
def shape(row, a, wide=58, tall=14, below=2):
    r, hole = row[0], row[4] / 2; x, y = r * math.cos(math.radians(a)), r * math.sin(math.radians(a)); return (x, y, hole), (x - wide / 2, y + hole + below, x + wide / 2, y + hole + below + tall)
def away(px, py, b): return math.hypot(max(b[0] - px, 0, px - b[2]), max(b[1] - py, 0, py - b[3]))
def boxes(a, b): dx, dy = max(a[0] - b[2], b[0] - a[2]), max(a[1] - b[3], b[1] - a[3]); return math.hypot(max(dx, 0), max(dy, 0)) if max(dx, dy) > 0 else max(dx, dy)
def gap(s, t): return min(math.dist(s[0][:2], t[0][:2]) - s[0][2] - t[0][2], away(*s[0][:2], t[1]) - s[0][2], away(*t[0][:2], s[1]) - t[0][2], boxes(s[1], t[1]))
turns = [a / 2 for a in range(340, 561)]; worst = {}
for k, row in enumerate(rows):
    inner = k == 3; at = lambda a, row=row: shape(row, a, *((78, 17, 3) if inner else ())); worst[f"ring {k + 1}, neighbours"] = min(gap(at(a), at(a + row[1])) for a in turns)
    corner = min(math.hypot(x, y) for a in turns for b in [at(a)[1]] for x in (b[0], b[2]) for y in (b[1], b[3])); worst[f"ring {k + 1}, names and the edge below"] = corner - (HUB if k in (0, 3) else rows[k - 1][2])
    if not inner: worst[f"ring {k + 1}, section name"] = row[3] - 5.5 - row[0] - row[4] / 2
    if k in (1, 2): worst[f"rings {k} and {k + 1}"] = min(gap(at(a), shape(rows[k - 1], b)) for a in turns[::2] for b in turns[::2] if abs(a - b) < 45)
for name, value in worst.items(): print(f"{value:6.1f}  {name}")
if min(worst.values()) < -.5: raise SystemExit("FAIL: something touches")
print("ok    nothing on the rings touches")
