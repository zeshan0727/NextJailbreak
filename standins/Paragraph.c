// The paragraph around a part of a text, for iOS 16.0's AttributedString, whose own search (_getBlock) stops the app for a line break at the
// very beginning, a part of nothing at the end, a carriage return at the end, and more. This is the version Apple published and mended later
// (swift-foundation, StringBlocks.swift, 13f712d), with 16.0's one difference: for the whole text there is no end of contents.
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { FindStart = 1, FindEnd = 2, FindContentsEnd = 4, AtLines = 8 };
struct Part { size_t from, to; };

// The separator that `i` belongs to: ends with it when going back, begins with it otherwise. CR LF is one.
static bool separator(const uint8_t *text, size_t count, size_t i, bool back, bool lines, struct Part *found) {
    uint8_t c = text[i];
    if (c == '\r') { *found = (struct Part){i, i + 1 < count && text[i + 1] == '\n' ? i + 2 : i + 1}; return true; }
    if (c == '\n') { *found = (struct Part){i && text[i - 1] == '\r' ? i - 1 : i, i + 1}; return true; }
    if (back ? c < 0x85 || c > 0xa9 : c < 0xc2 || c > 0xe2) return false;
    size_t from = i;
    if (back) { if (c == 0x85) { if (i < 1) return false; from = i - 1; } else { if (i < 2) return false; from = i - 2; } }
    const uint8_t *s = text + from; size_t left = count - from;
    if (left >= 3 && s[0] == 0xe2 && s[1] == 0x80 && (s[2] == 0xa9 || (lines && s[2] == 0xa8))) { *found = (struct Part){from, from + 3}; return !back || from + 2 == i; }
    if (lines && left >= 2 && s[0] == 0xc2 && s[1] == 0x85) { *found = (struct Part){from, from + 2}; return !back || from + 1 == i; }
    return false;
}

// out: start, end, end of contents; -1 for one that was not asked for. `whole`: the part was given as "everything".
__attribute__((visibility("hidden")))
void encoreParagraphSearch(const uint8_t *text, long count_, long lower_, long upper_, long options, bool whole, long *out) {
    size_t count = (size_t)count_, lower = (size_t)lower_, upper = (size_t)upper_; const bool lines = options & AtLines; struct Part s;
    out[0] = out[1] = out[2] = -1;
    if (whole) { lower = 0; upper = count; }
    else if (!lower && upper == count) { out[0] = 0; out[1] = count_; return; }
    else if (lower > count || upper > count || lower > upper) { out[0] = 0; out[1] = out[2] = count_; return; }
    if (options & FindStart) {
        size_t start = 0;
        if (lower) {
            size_t i = lower - 1; bool search = true;
            if (lower < count && text[lower] == '\n' && text[i] == '\r') { if (i) i--; else search = false; }
            while (search) {
                if (separator(text, count, i, true, lines, &s)) { start = i + 1; break; }
                if (!i) break;
                i--;
            }
        }
        out[0] = (long)start;
    }
    if (options & (FindEnd | FindContentsEnd)) {
        size_t i = lower == upper ? upper : upper - 1;
        bool found = i < count && separator(text, count, i, true, lines, &s);
        for (; !found && i < count; i++) if (separator(text, count, i, false, lines, &s)) found = true;
        out[1] = found ? (long)s.to : count_; out[2] = found ? (long)s.from : count_;
    }
}
