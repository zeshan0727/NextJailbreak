#include "Look.h"
#include <fcntl.h>
#include <mach-o/fixup-chains.h>
#include <mach-o/loader.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

bool lookOpen(struct Look *k, const char *path) {
    *k = (struct Look){0}; int f = open(path, O_RDONLY | O_CLOEXEC); struct stat st;
    if (f < 0) return false;
    if (!fstat(f, &st) && (size_t)st.st_size > sizeof(struct mach_header_64)) { void *p = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, f, 0); if (p != MAP_FAILED) { k->file = p; k->size = (size_t)st.st_size; } }
    close(f);
    const struct mach_header_64 *h = (const void *)k->file;
    if (!h || h->magic != MH_MAGIC_64 || sizeof *h + h->sizeofcmds > k->size) { lookClose(k); return false; }
    const struct load_command *c = (const void *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)c)->segname, SEG_TEXT)) k->base = ((const struct segment_command_64 *)c)->vmaddr;
        if (c->cmd == LC_DYLD_CHAINED_FIXUPS) { uint32_t o = ((const struct linkedit_data_command *)c)->dataoff; if (o < k->size) k->fixups = k->file + o; }
    }
    return true;
}
void lookClose(struct Look *k) { if (k->file) munmap((void *)k->file, k->size); *k = (struct Look){0}; }

const uint8_t *lookAt(const struct Look *k, uint64_t offset, size_t size) {
    const struct mach_header_64 *h = (const void *)k->file; const struct load_command *c = (const void *)(h + 1); uint64_t a = k->base + offset;
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        const struct segment_command_64 *s = (const void *)c;
        if (c->cmd != LC_SEGMENT_64 || a < s->vmaddr || a + size > s->vmaddr + s->filesize) continue;
        uint64_t at = s->fileoff + a - s->vmaddr;
        return at + size <= k->size ? k->file + at : NULL;
    }
    return NULL;
}

static const char *importName(const struct Look *k, uint32_t i) {
    const struct dyld_chained_fixups_header *h = (const void *)k->fixups;
    if (!h || h->symbols_format || i >= h->imports_count) return NULL;
    const uint8_t *e = k->fixups + h->imports_offset; uint64_t at;
    if (h->imports_format == DYLD_CHAINED_IMPORT) at = ((const struct dyld_chained_import *)e)[i].name_offset;
    else if (h->imports_format == DYLD_CHAINED_IMPORT_ADDEND) at = ((const struct dyld_chained_import_addend *)e)[i].name_offset;
    else if (h->imports_format == DYLD_CHAINED_IMPORT_ADDEND64) at = ((const struct dyld_chained_import_addend64 *)e)[i].name_offset;
    else return NULL;
    const uint8_t *n = k->fixups + h->symbols_offset + at;
    return n < k->file + k->size && memchr(n, 0, (size_t)(k->file + k->size - n)) ? (const char *)n : NULL;
}
static bool text(const struct Look *k, uint64_t offset, char *out, size_t size) {
    size_t n = 0;
    for (; n + 1 < size; n++) {
        const uint8_t *c = lookAt(k, offset + n, 1);
        if (!c || (*c && (*c < 0x20 || *c > 0x7e))) return false;
        out[n] = (char)*c; if (!*c) break;
    }
    out[n] = 0;
    return n > 1;
}
static bool descriptor(const struct Look *k, uint64_t offset, char *out, size_t size, int depth) {
    int32_t w[3]; const uint8_t *d = offset & 3 ? NULL : lookAt(k, offset, 12);
    if (!d || depth > 5) return false;
    memcpy(w, d, 12); uint32_t flags = (uint32_t)w[0], kind = flags & 0x1f; char own[128] = "", outer[256] = "";
    if ((flags & 0xff00) || (kind > 4 && kind < 16) || kind > 18 || (kind != 1 && kind != 2 && kind != 4 && (!w[2] || !text(k, offset + 8 + (int64_t)w[2], own, sizeof own)))) return false;
    if (kind && w[1]) {
        uint64_t p = offset + 4 + (int64_t)(w[1] & ~1); uint64_t v; const uint8_t *q;
        if (!(w[1] & 1)) { if (!descriptor(k, p, outer, sizeof outer, depth + 1)) return false; }
        else if ((q = lookAt(k, p, 8))) { memcpy(&v, q, 8); const char *n = v >> 63 ? importName(k, v & 0xffffff) : NULL; snprintf(outer, sizeof outer, "%s", n ? n : "?"); }
    }
    snprintf(out, size, "%s%s%s", outer, *outer && *own ? "." : "", own);
    return true;
}
bool lookName(const struct Look *k, uint64_t offset, char *name, size_t size) {
    const uint8_t *p = lookAt(k, offset, 8); uint64_t v;
    if (!p) return false;
    memcpy(&v, p, 8);
    if (v >> 63 && !(offset & 7)) { const char *n = importName(k, v & 0xffffff); if (n) { snprintf(name, size, "import %s", n); return true; } }
    char t[300];
    if (descriptor(k, offset, t, sizeof t, 0)) { snprintf(name, size, "type %s", t); return true; }
    if (text(k, offset, t, 80)) { snprintf(name, size, "text \"%s\"", t); return true; }
    return false;
}

void lookReferences(const struct Look *k, uint64_t from, uint64_t to, LookFound found, void *context) {
    uint64_t pages[32]; bool known[32] = {false}; char name[400];
    for (uint64_t at = from & ~3ull; at + 4 <= to; at += 4) {
        const uint8_t *p = lookAt(k, at, 4); uint32_t i;
        if (!p) return;
        memcpy(&i, p, 4);
        if ((i & 0x9f000000) == 0x90000000) {                                      // adrp
            int64_t m = (int64_t)((uint64_t)((i >> 5 & 0x7ffff) << 2 | (i >> 29 & 3)) << 43) >> 31;
            pages[i & 31] = (((k->base + at) & ~0xfffull) + (uint64_t)m) - k->base; known[i & 31] = true; continue;
        }
        uint32_t base = i >> 5 & 31; uint64_t target = 0; bool is = false;
        if ((i & 0xffc00000) == 0xf9400000 && known[base]) { target = pages[base] + (i >> 10 & 0xfff) * 8; is = true; }       // ldr
        else if ((i & 0xffc00000) == 0x91000000 && known[base]) { target = pages[base] + (i >> 10 & 0xfff); is = true; }      // add
        else if ((i & 0x9f000000) == 0x10000000) { target = at + (uint64_t)((int64_t)((uint64_t)((i >> 5 & 0x7ffff) << 2 | (i >> 29 & 3)) << 43) >> 43); is = true; }   // adr
        if (is && lookName(k, target, name, sizeof name)) found(context, at, target, name);
        if (i >> 26 == 0x25) {                                                    // bl: into a stub, or a function of its own
            uint64_t t = at + (uint64_t)((int64_t)((uint64_t)(i & 0x3ffffff) << 38) >> 36); uint32_t s[3]; const uint8_t *q = lookAt(k, t, 12);
            if (q) { memcpy(s, q, 12);
                if ((s[0] & 0x9f00001f) == 0x90000010 && (s[1] & 0xffc003ff) == 0xf9400210) {
                    int64_t m = (int64_t)((uint64_t)((s[0] >> 5 & 0x7ffff) << 2 | (s[0] >> 29 & 3)) << 43) >> 31;
                    uint64_t slot = (((k->base + t) & ~0xfffull) + (uint64_t)m) - k->base + (s[1] >> 10 & 0xfff) * 8;
                    if (lookName(k, slot, name, sizeof name)) found(context, at, slot, name);
                }
            }
        } else if (!((i & 0xffc00000) == 0xf9400000 || (i & 0xffc00000) == 0x91000000)) continue;
        if ((i & 31) < 31 && (i >> 26) != 0x25) known[i & 31] = false;             // the register has something else now
    }
}
