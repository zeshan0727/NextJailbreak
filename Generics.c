// A guard on the app's requests for generic types and witness tables. iOS 16.0's runtime reads through whatever it is given; an app made
// for a newer iOS can hand it a type that is not there (NULL), and the app stops far from the cause.
//
// A missing `some View` is the common case: Encore answers it with the empty tuple and no witness table. The runtime keeps that request,
// and compares later ones with it by reading what each table is of (MetadataCacheKey::compareWitnessTables): address 0.
//
// Every request is noted before it is made, in a file that outlives a crash: the type, its arguments, and who asked. A witness table that
// is missing is looked up by its type and protocol; if there is none, the type becomes SwiftUI's EmptyView (or EmptyModifier): it is one
// of the choices of an `if #available`, which has to exist but is not used here.
//
// Only the app's own imports are changed (kReplaced); nothing is hooked. Layouts: include/swift/ABI/Metadata.h, GenericContext.h.
#include "Generics.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

enum { Lines = 64, Width = 400, MostArguments = 64 };
static char *page;
static _Atomic unsigned next;
static const char *program;

struct Line { char *at; size_t n; };
static void add(struct Line *l, const char *s, size_t n) {
    if (!l->at) return;
    if (n > Width - 1 - l->n) n = Width - 1 - l->n;
    memcpy(l->at + l->n, s, n); l->n += n;
}
static void put(struct Line *l, const char *s) { add(l, s, strlen(s)); }
static void number(struct Line *l, uint64_t v, unsigned base) {
    char t[24]; size_t i = sizeof t;
    do t[--i] = "0123456789abcdef"[v % base]; while (v /= base);
    add(l, t + i, sizeof t - i);
}
static struct Line line(char first) {
    struct Line l = {NULL, 0};
    if (!page) return l;
    unsigned n = atomic_fetch_add(&next, 1); l.at = page + n % Lines * Width;
    memset(l.at, ' ', Width - 1); add(&l, &first, 1); put(&l, " #"); number(&l, n, 10); put(&l, " ");
    return l;
}
static void done(struct Line *l) { if (l->at) l->at[0] = '.'; }

static const void *relative(const int32_t *field) { return *field ? (const char *)field + *field : NULL; }
static const void *relativeIndirect(const int32_t *field, int32_t flags) {
    const char *at = (const char *)field + (*field & ~flags);
    return !(*field & ~flags) ? NULL : *field & 1 ? *(const void *const *)at : at;
}
static void descriptorName(struct Line *l, const uint32_t *d, int depth) {
    if ((uintptr_t)d < 4096) { put(l, "NONE"); return; }
    uint32_t kind = d[0] & 0x1f; const uint32_t *parent = relativeIndirect((const int32_t *)d + 1, 1);
    if (kind && parent && depth < 6) { descriptorName(l, parent, depth + 1); if (kind != 1 && kind != 2) put(l, "."); }
    const char *name = kind == 1 || kind == 2 ? NULL : relative((const int32_t *)d + 2);
    if (name) put(l, name);
}
static void typeName(struct Line *l, const uintptr_t *type) {
    if ((uintptr_t)type < 4096) { put(l, "MISSING"); return; }
    uintptr_t kind = type[0];
    if (kind >= 0x200 && kind <= 0x203) descriptorName(l, (const uint32_t *)type[1], 0);
    else if (kind > 0x7ff) { if (type[4] & 2 && type[8]) descriptorName(l, (const uint32_t *)type[8], 0); else put(l, "class"); }
    else { put(l, "kind "); number(l, kind, 16); }
}

// Which parameter a requirement is about: x, q_, q0_, q1_... -1 for something inside of one.
static int parameterIndex(const char *m) {
    if (!m) return -1;
    if (m[0] == 'x' && !m[1]) return 0;
    if (m[0] != 'q') return -1;
    if (m[1] == '_' && !m[2]) return 1;
    int n = 0; const char *p = m + 1;
    for (; *p >= '0' && *p <= '9' && n < 1000; p++) n = n * 10 + *p - '0';
    return p > m + 1 && p[0] == '_' && !p[1] ? n + 2 : -1;
}

struct Empties empties;
static void findEmpties(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    extern void encoreLoadEmpties(void);
    pthread_once(&once, encoreLoadEmpties);
}
__attribute__((visibility("hidden"))) void encoreLoadEmpties(void) {
    void *ui = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY);
    if (!ui || empties.view) return;
    empties.conforms = (Conforms)dlsym(RTLD_DEFAULT, "swift_conformsToProtocol");
    empties.viewProtocol = dlsym(ui, "$s7SwiftUI4ViewMp"); empties.modifierProtocol = dlsym(ui, "$s7SwiftUI12ViewModifierMp");
    empties.viewTable = dlsym(ui, "$s7SwiftUI9EmptyViewVAA0D0AAWP"); empties.modifierTable = dlsym(ui, "$s7SwiftUI13EmptyModifierVAA04ViewD0AAWP");
    empties.modifier = dlsym(ui, "$s7SwiftUI13EmptyModifierVN"); empties.view = dlsym(ui, "$s7SwiftUI9EmptyViewVN");
}

// Copies the arguments with the missing ones filled. False if there is nothing missing.
static bool fill(const uint32_t *d, const void *const *arguments, const void **copy, struct Line *l) {
    const uint8_t *generic = (const uint8_t *)d + ((d[0] & 0x1f) == 16 ? 44 : 28) + 8; uint16_t count[4];    // parameters, requirements, key arguments, flags
    memcpy(count, generic, sizeof count);
    number(l, count[0], 10); put(l, "+"); number(l, count[1], 10); put(l, "/"); number(l, count[2], 10);
    if ((uintptr_t)arguments < 4096) { put(l, " NO ARGUMENTS"); return false; }
    if (count[2] > MostArguments) return false;
    const uint8_t *parameters = generic + 8; unsigned at = 0; int place[MostArguments]; bool missing = false;
    for (unsigned i = 0; i < count[0]; i++) {
        if (parameters[i] & 0x3f) { put(l, " list"); return false; }                                         // Encore's own business
        if (i < MostArguments) place[i] = -1;
        if (!(parameters[i] & 0x80)) continue;
        if (at >= count[2]) return false;
        put(l, at ? ", " : ": "); typeName(l, arguments[at]);
        copy[at] = arguments[at]; missing |= (uintptr_t)arguments[at] < 4096;
        if (i < MostArguments) place[i] = (int)at;
        at++;
    }
    const uint32_t *requirement = (const uint32_t *)(((uintptr_t)parameters + count[0] + 3) & ~(uintptr_t)3);
    unsigned types = at;
    for (unsigned i = 0; i < count[1]; i++, requirement += 3) {
        if ((requirement[0] & 0x1f) || !(requirement[0] & 0x80)) continue;                                   // of a protocol, with a witness table
        if (at >= count[2]) return false;
        copy[at] = arguments[at];
        const void *protocol = relativeIndirect((const int32_t *)requirement + 2, 3);
        // guardConformance cannot know the protocol: its answer is right for a View, and as good as none for others.
        bool ours = empties.viewTable && arguments[at] == empties.viewTable, gone = (uintptr_t)arguments[at] < 4096 || (ours && protocol != empties.viewProtocol);
        put(l, gone ? "; NO TABLE for " : "; ");
        if (gone || !protocol) descriptorName(l, protocol, 0); else put(l, "ok");
        int p = parameterIndex(relative((const int32_t *)requirement + 1)), of = p >= 0 && p < MostArguments && (unsigned)p < count[0] ? place[p] : -1;
        if (ours && !gone && of >= 0 && copy[of] != empties.view) { copy[of] = empties.view; missing = true; }   // one type for the same thing
        if (gone) {
            findEmpties(); missing = true;
            const void *type = of >= 0 ? copy[of] : NULL, *found = NULL;
            if (protocol && (uintptr_t)type >= 4096 && empties.conforms) found = empties.conforms(type, protocol);
            if (found) { copy[at] = found; put(l, " (found)"); }
            else if (protocol && (protocol == empties.viewProtocol || protocol == empties.modifierProtocol)) {
                const bool modifier = protocol == empties.modifierProtocol;
                copy[at] = modifier ? empties.modifierTable : empties.viewTable;
                if (of >= 0) copy[of] = modifier ? empties.modifier : empties.view;       // the two belong together
                put(l, " (empty)");
            } else if (empties.viewTable) {
                // Nothing is known to fit. A table that says what it is of can at least be compared.
                static const void *none[128]; none[0] = *(const void *const *)empties.viewTable;
                copy[at] = none; put(l, " (none)");
            }
        }
        at++;
    }
    for (unsigned i = 0; i < types; i++) if ((uintptr_t)copy[i] < 4096) { findEmpties(); copy[i] = empties.view; }
    for (; at < count[2]; at++) copy[at] = arguments[at];
    return missing;
}

static void from(struct Line *l, const void *caller) { put(l, " from +"); number(l, (uint64_t)((const char *)caller - program), 10); }
static void tell(const struct Line *l) {
    static _Atomic int told;
    if (l->at && atomic_fetch_add(&told, 1) < 40) { char t[Width + 1]; memcpy(t, l->at, l->n); t[l->n] = '\n'; (void)!write(STDERR_FILENO, t, l->n + 1); }
}

static GenericMetadata genericMetadata;
static struct Response guardGeneric(size_t request, const void *const *arguments, const void *description) {
    struct Line l = line('!'); const void *caller = __builtin_return_address(0);
    from(&l, caller); put(&l, " ");
    if ((uintptr_t)description < 4096) {
        put(&l, "NO TYPE"); findEmpties(); tell(&l);
        if (empties.view) { done(&l); return (struct Response){empties.view, 0}; }
    } else {
        descriptorName(&l, description, 0); put(&l, " ");
        const void *copy[MostArguments];
        if (fill(description, arguments, copy, &l)) {
            tell(&l);
            struct Response r = genericMetadata(request, copy, description);
            done(&l); return r;
        }
    }
    struct Response r = genericMetadata(request, arguments, description);
    done(&l);
    return r;
}

// A `some View` of a newer SwiftUI: no descriptor. Index 0 is the type, the others are its witness tables.
static GenericMetadata4 opaqueType;
static struct Response guardOpaque(size_t request, const void *const *arguments, const void *descriptor, unsigned index) {
    if (descriptor) return opaqueType(request, arguments, descriptor, index);
    findEmpties();
    return empties.view ? (struct Response){index ? empties.viewTable : empties.view, 0} : opaqueType(request, arguments, descriptor, index);
}
static Conformance opaqueTable;
static const void *guardConformance(const void *const *arguments, const void *descriptor, unsigned index) {
    if (descriptor) return opaqueTable(arguments, descriptor, index);
    struct Line l = line('.'); from(&l, __builtin_return_address(0)); put(&l, " NO some View "); number(&l, index, 10); tell(&l);
    findEmpties();
    return empties.viewTable ? empties.viewTable : opaqueTable(arguments, descriptor, index);
}

// Without the conformance there is no telling which protocol was meant. The runtime would read it; none is given instead, and
// guardGeneric looks for the table where the protocol is known.
static WitnessTable witnessTable;
static const void *guardWitness(const void *conformance, const void *type, const void *const *arguments) {
    if ((uintptr_t)conformance >= 4096 && (uintptr_t)type >= 4096) return witnessTable(conformance, type, arguments);
    struct Line l = line('!');
    from(&l, __builtin_return_address(0)); put(&l, (uintptr_t)conformance < 4096 ? " NO CONFORMANCE of " : " a conformance of "); typeName(&l, type);
    findEmpties(); tell(&l);
    const void *r = NULL;
    if ((uintptr_t)conformance >= 4096) r = witnessTable(conformance, type, arguments);
    else if (type && type == empties.view) r = empties.viewTable;
    else if (type && type == empties.modifier) r = empties.modifierTable;
    done(&l);
    return r;
}

void encoreGenericsStart(const void *image, const char *path) {
    program = image; findEmpties();
    int file = path ? open(path, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0644) : -1;
    if (file < 0) return;
    if (!ftruncate(file, Lines * Width)) {
        void *p = mmap(NULL, Lines * Width, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
        if (p != MAP_FAILED) { memset(p, ' ', Lines * Width); for (int i = 0; i < Lines; i++) ((char *)p)[(i + 1) * Width - 1] = '\n'; page = p; }
    }
    close(file);
}
void *encoreGenericsGuard(const char *name, void *original) {
    if (original == (void *)guardGeneric || original == (void *)guardWitness || original == (void *)guardOpaque || original == (void *)guardConformance) return NULL;
    if (!strcmp(name, "_swift_getGenericMetadata")) { genericMetadata = (GenericMetadata)original; return (void *)guardGeneric; }
    if (!strcmp(name, "_swift_getWitnessTable")) { witnessTable = (WitnessTable)original; return (void *)guardWitness; }
    if (!strcmp(name, "_swift_getOpaqueTypeMetadata2")) { opaqueType = (GenericMetadata4)original; return (void *)guardOpaque; }
    if (!strcmp(name, "_swift_getOpaqueTypeConformance2")) { opaqueTable = (Conformance)original; return (void *)guardConformance; }
    return NULL;
}
