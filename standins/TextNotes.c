// The last changes of attributes, one line each, in a file that outlives a crash. A line begins with "!" until the change is done.
// Characters are noted by kind only, never the text.
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

enum { Lines = 64, Width = 120 };
static char *page;
static _Atomic unsigned next;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void start(void) {
    const char *home = getenv("HOME"); char path[1024];
    if (!home || snprintf(path, sizeof path, "%s/Library/Caches/encore-rhfix-text.txt", home) >= (int)sizeof path) return;
    int file = open(path, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (file < 0) return;
    if (!ftruncate(file, Lines * Width)) {
        void *p = mmap(NULL, Lines * Width, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
        if (p != MAP_FAILED) { memset(p, ' ', Lines * Width); for (int i = 0; i < Lines; i++) ((char *)p)[(i + 1) * Width - 1] = '\n'; page = p; }
    }
    close(file);
}

static const char *kind(uint32_t c, char other[8]) {
    switch (c) {
        case UINT32_MAX: return "none"; case '\n': return "LF"; case '\r': return "CR"; case 0x85: return "NEL"; case 0x2028: return "LS";
        case 0x2029: return "PS"; case 0xfffc: return "object"; case ' ': return "space";
    }
    snprintf(other, 8, "%dbyte", c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4);
    return other;
}

static const char *const kWhat[] = {"part set", "part merge", "part replace", "text set", "text merge", "text replace"};
static int32_t write_(const char *text) {
    pthread_once(&once, start);
    if (!page) return -1;
    unsigned number = atomic_fetch_add(&next, 1), line = number % Lines; char whole[Width], *at = page + line * Width;
    int n = snprintf(whole, sizeof whole, "%c #%u %s", text[0], number, text + 2);
    if (n > Width - 1) n = Width - 1;
    memset(at, ' ', Width - 1); memcpy(at, whole, (size_t)n);
    return (int32_t)line;
}

int32_t encoreTextBegin(int32_t what, uint32_t before, uint32_t first, uint32_t last, uint32_t after, long length) {
    char text[Width + 1], k[4][8];
    snprintf(text, sizeof text, "! %s, length %ld, before %s, first %s, last %s, after %s", kWhat[what], length, kind(before, k[0]), kind(first, k[1]),
             kind(last, k[2]), kind(after, k[3]));
    return write_(text);
}
void encoreTextLeftOut(int32_t what, int32_t beyond) {
    char text[Width + 1]; snprintf(text, sizeof text, "- %s, left out: %s", kWhat[what], beyond ? "beyond the text" : "empty"); write_(text);
}
void encoreTextEnd(int32_t line) { if (line >= 0) page[line * Width] = '.'; }
