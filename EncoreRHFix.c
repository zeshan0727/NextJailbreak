// EncoreRHFix: lets Encore Lite's library edit read-only pages of an app on A12 and newer chips.
//
// EncoreApps16 (writeImage in scripts/modern/swiftrt/proto/packs.cpp) corrects Swift records inside an app's __TEXT segment. It
// prepares a changed copy of the page and calls vm_remap to put it over the original. From the A12 on, iOS marks executable
// mappings as permanent: vm_map_delete leaves them where they are, and vm_remap ends with KERN_NO_SPACE. Encore stops the app then.
// vm_protect with VM_PROT_COPY is the one call that may replace such a page (vmkf_remap_prot_copy), and what ElleKit uses.
//
// This takes the place of vm_remap for EncoreApps16 only, by changing its import.
//
// It also mends mistakes of iOS 16.0: see skipEmptyLiteral and ClassNames.c.
#include "ClassNames.h"
#include "Generics.h"
#include "Screens.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <os/log.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

typedef kern_return_t (*Remap)(vm_map_t, vm_address_t *, vm_size_t, vm_address_t, int, vm_map_t, vm_address_t, boolean_t, vm_prot_t *,
                               vm_prot_t *, vm_inherit_t);
static Remap systemRemap;

extern const struct mach_header *dyld_image_header_containing_address(const void *address) __attribute__((weak_import));

typedef void (^EachSection)(const struct segment_command_64 *segment, const struct section_64 *section, intptr_t slide);
static intptr_t slideOf(const struct mach_header_64 *header) {
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        const struct segment_command_64 *s = (const void *)c;
        if (c->cmd == LC_SEGMENT_64 && !strcmp(s->segname, SEG_TEXT)) return (intptr_t)header - (intptr_t)s->vmaddr;
    }
    return 0;
}
static void eachSection(const struct mach_header_64 *header, EachSection block) {
    intptr_t slide = slideOf(header);
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *s = (const void *)c;
        const struct section_64 *sections = (const void *)(s + 1);
        for (uint32_t n = 0; n < s->nsects; n++) block(s, &sections[n], slide);
    }
}

// Is there code on the page? Then no other thread may run while the page is writable, because it cannot be executable meanwhile.
static bool holdsCode(vm_address_t page, vm_size_t size) {
    const struct mach_header_64 *header = dyld_image_header_containing_address ? (const void *)dyld_image_header_containing_address((const void *)page) : NULL;
    if (!header || header->magic != MH_MAGIC_64) return true;
    __block bool code = false;
    eachSection(header, ^(const struct segment_command_64 *segment, const struct section_64 *section, intptr_t slide) {
        (void)segment;
        vm_address_t from = (vm_address_t)section->addr + slide;
        if (section->flags & (S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS)) code |= from < page + size && page < from + section->size;
    });
    return code;
}

// Nothing between these two may allocate or take a lock: a stopped thread could hold it. Encore calls writeImage under a lock of its own.
struct Others { thread_act_array_t list; mach_msg_type_number_t count; thread_act_t self; };
static struct Others stopOthers(void) {
    struct Others o = {NULL, 0, mach_thread_self()};
    if (task_threads(mach_task_self(), &o.list, &o.count) != KERN_SUCCESS) { o.list = NULL; o.count = 0; }
    for (mach_msg_type_number_t i = 0; i < o.count; i++)
        if (o.list[i] != o.self && thread_suspend(o.list[i]) != KERN_SUCCESS) { mach_port_deallocate(mach_task_self(), o.list[i]); o.list[i] = MACH_PORT_NULL; }
    return o;
}
static void continueOthers(struct Others o) {
    for (mach_msg_type_number_t i = 0; i < o.count; i++) {
        if (o.list[i] == MACH_PORT_NULL) continue;
        if (o.list[i] != o.self) thread_resume(o.list[i]);
        mach_port_deallocate(mach_task_self(), o.list[i]);
    }
    if (o.list) vm_deallocate(mach_task_self(), (vm_address_t)o.list, o.count * sizeof *o.list);
    mach_port_deallocate(mach_task_self(), o.self);
}

static kern_return_t replacePage(vm_map_t task, vm_address_t *target, vm_size_t size, vm_address_t mask, int flags, vm_map_t sourceTask,
                                 vm_address_t source, boolean_t copy, vm_prot_t *current, vm_prot_t *maximum, vm_inherit_t inheritance) {
    vm_address_t region = target ? *target : 0;
    vm_size_t regionSize = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    if (task != mach_task_self() || sourceTask != task || !target || (flags & VM_FLAGS_ANYWHERE) || !(flags & VM_FLAGS_OVERWRITE) ||
        vm_region_64(task, &region, &regionSize, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &object) != KERN_SUCCESS ||
        region > *target || region + regionSize < *target + size)
        return systemRemap(task, target, size, mask, flags, sourceTask, source, copy, current, maximum, inheritance);

    const bool code = (info.protection & VM_PROT_EXECUTE) && holdsCode(*target, size);
    struct Others others = {NULL, 0, MACH_PORT_NULL};
    if (code) others = stopOthers();
    kern_return_t result = vm_protect(task, *target, size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY), back = KERN_SUCCESS;
    if (result == KERN_SUCCESS) {
        volatile uint64_t *to = (volatile uint64_t *)*target; const uint64_t *from = (const uint64_t *)source;
        for (vm_size_t i = 0; i < size / sizeof *from; i++) if (to[i] != from[i]) to[i] = from[i];
        back = vm_protect(task, *target, size, false, info.protection);
        if (back != KERN_SUCCESS && !code) back = vm_protect(task, *target, size, false, VM_PROT_READ);     // records need no more
        if (code) sys_icache_invalidate((void *)*target, size);
    }
    if (code) continueOthers(others);
    if (result != KERN_SUCCESS || back != KERN_SUCCESS)
        os_log_error(OS_LOG_DEFAULT, "EncoreRHFix: page %p: %d, %d", (void *)*target, result, back);
    if (current) *current = info.protection;
    if (maximum) *maximum = info.max_protection;
    return result != KERN_SUCCESS ? result : back;
}

// Point the library's import of `name` to `replacement`. Returns how many pointers were changed.
static int rebind(const struct mach_header_64 *header, const char *name, void *replacement, void **original) {
    const struct symtab_command *symbols = NULL; const struct dysymtab_command *dynamic = NULL; const struct segment_command_64 *linkedit = NULL;
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd == LC_SYMTAB) symbols = (const void *)c;
        if (c->cmd == LC_DYSYMTAB) dynamic = (const void *)c;
        if (c->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)c)->segname, SEG_LINKEDIT)) linkedit = (const void *)c;
    }
    if (!symbols || !dynamic || !linkedit) return 0;
    const char *base = (const char *)(linkedit->vmaddr - linkedit->fileoff + slideOf(header));
    const struct nlist_64 *list = (const void *)(base + symbols->symoff);
    const char *strings = base + symbols->stroff;
    const uint32_t *indirect = (const void *)(base + dynamic->indirectsymoff);
    __block int changed = 0;
    eachSection(header, ^(const struct segment_command_64 *segment, const struct section_64 *section, intptr_t slide) {
        (void)segment;
        uint32_t type = section->flags & SECTION_TYPE;
        if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS) return;
        void **pointers = (void **)(section->addr + slide);
        for (uint32_t i = 0; i < section->size / sizeof(void *) && section->reserved1 + i < dynamic->nindirectsyms; i++) {
            uint32_t index = indirect[section->reserved1 + i];
            if (index & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) || index >= symbols->nsyms) continue;
            if (strcmp(strings + list[index].n_un.n_strx, name)) continue;
            vm_address_t page = (vm_address_t)&pointers[i] & ~(vm_address_t)(vm_page_size - 1);
            if (vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) continue;
            if (pointers[i] != replacement) *original = pointers[i];
            pointers[i] = replacement;
            vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ);
            changed++;
        }
    });
    return changed;
}

// ---------------------------------------------------------------------------------------------------- iOS 16.0

// Compiler.ByteCodeGen.emitQuotedLiteral(_:) takes the last character of an all-ASCII text, and an empty one counts as that: iOS 16.0
// stops the app. Swift's fix is fc36828 of swift-experimental-string-processing (`&& !s.isEmpty`), in later versions of iOS 16. Encore
// makes such an expression itself (shims/mobile/Regex.swift). An empty text needs no code: return before the function begins.
//
// A Swift string is in x0 and x1. Bit 61 of x1: the text is in the registers, and its length in bits 56 to 59. Otherwise the length is
// in the lower 48 bits of x0. x20 and x21 (self, error) stay as they are.
#if defined(__arm64__) && !defined(__arm64e__)
#define HAS_LITERAL_FIX 1
__attribute__((used, visibility("hidden"))) void *encoreRHFixLiteral;
__attribute__((naked, used)) static void skipEmptyLiteral(void) {
    __asm__("tbz x1, #61, 1f\n"
            "ubfx x17, x1, #56, #4\n"
            "b 2f\n"
            "1: ubfx x17, x0, #0, #48\n"
            "2: cbz x17, 3f\n"
            "adrp x16, _encoreRHFixLiteral@PAGE\n"
            "ldr x16, [x16, _encoreRHFixLiteral@PAGEOFF]\n"
            "br x16\n"
            "3: ret\n");
}
#endif

// The function has no exported name, so its place is known by the library's build.
static const struct { uint8_t build[16]; uint32_t offset; } kLiteral[] = {
    // iOS 16.0 (20A362), iPhone 14 Pro Max
    {{0xc6, 0x7c, 0xcf, 0x7a, 0x67, 0xf5, 0x39, 0xd6, 0x9d, 0xa2, 0x25, 0x2e, 0xed, 0x98, 0x3f, 0xfa}, 217608},
};
extern void MSHookFunction(void *symbol, void *replacement, void **original);

static const char *mendLiteral(const struct mach_header_64 *header) {
#ifdef HAS_LITERAL_FIX
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd != LC_UUID) continue;
        for (size_t n = 0; n < sizeof kLiteral / sizeof *kLiteral; n++) {
            if (memcmp(((const struct uuid_command *)c)->uuid, kLiteral[n].build, 16)) continue;
            MSHookFunction((char *)header + kLiteral[n].offset, (void *)skipEmptyLiteral, &encoreRHFixLiteral);
            return encoreRHFixLiteral ? "mended" : "not mended";
        }
    }
#else
    (void)header; (void)kLiteral;
#endif
    return "not needed or unknown";
}

// The Objective-C runtime asks this for the name of a generic Swift class. iOS keeps its say, except where its answer would stop the app.
static objc_hook_lazyClassNamer iosClassName;
static const char *classNamer(Class class) {
    bool iosCan = true, swift = ((const uintptr_t *)(const void *)class)[4] & 2;
    char *own = swift ? encoreClassName((const void *)class, &iosCan) : NULL;
    if (iosCan || !own) {
        const char *name = iosClassName(class);             // none: too long for it
        if (name || !own) { free(own); return name; }
    }
    dprintf(STDERR_FILENO, "EncoreRHFix: named a class iOS cannot name: %.400s\n", own);
    return own;
}
static const char *mendNames(void) {
    // Swift sets its own namer when it starts, and the last one set is asked first: have Swift start before.
    dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOW);
    objc_setHook_lazyClassNamer(classNamer, &iosClassName);
    Dl_info info;
    return iosClassName && dladdr((const void *)iosClassName, &info) && info.dli_fname && strstr(info.dli_fname, "libswiftCore") ? "mended" : "not mended";
}

// ---------------------------------------------------------------------------------------------------- what this iOS lacks

// Encore binds what neither iOS nor EncoreApps16 has to NULL. On iOS 16.0 that includes things the developer's 16.7 has: ActivityKit and
// a little of SwiftUI. standins/ has them. An image's imports are in its chained fixups; dyld has replaced the chains in memory, so they
// are read from the file, and every place that is still NULL gets the stand-in. Nothing that has a value is changed.
#include <mach-o/fixup-chains.h>
#include <sys/mman.h>
#include <sys/stat.h>

struct Imports { const uint8_t *entries; const char *names; uint32_t count, format; };
static const char *importName(const struct Imports *in, uint32_t i) {
    if (in->format == DYLD_CHAINED_IMPORT) return in->names + ((const struct dyld_chained_import *)in->entries)[i].name_offset;
    if (in->format == DYLD_CHAINED_IMPORT_ADDEND) return in->names + ((const struct dyld_chained_import_addend *)in->entries)[i].name_offset;
    return in->names + ((const struct dyld_chained_import_addend64 *)in->entries)[i].name_offset;
}

typedef void (^EachImport)(void **place, uint32_t import, uint64_t addend);
static bool eachImport(const struct mach_header_64 *header, const char *path, struct Imports *in, EachImport block) {
    const struct linkedit_data_command *fixups = NULL; const struct segment_command_64 *linkedit = NULL, *segments[32] = {NULL};
    uint32_t segmentCount = 0;
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd == LC_DYLD_CHAINED_FIXUPS) fixups = (const void *)c;
        if (c->cmd != LC_SEGMENT_64) continue;
        if (segmentCount < 32) segments[segmentCount] = (const void *)c;
        segmentCount++;
        if (!strcmp(((const struct segment_command_64 *)c)->segname, SEG_LINKEDIT)) linkedit = (const void *)c;
    }
    if (!fixups || !linkedit || segmentCount > 32) return false;
    const uint8_t *data = (const uint8_t *)(linkedit->vmaddr - linkedit->fileoff + slideOf(header)) + fixups->dataoff;
    const struct dyld_chained_fixups_header *h = (const void *)data;
    if (h->symbols_format || h->imports_format < DYLD_CHAINED_IMPORT || h->imports_format > DYLD_CHAINED_IMPORT_ADDEND64) return false;
    *in = (struct Imports){data + h->imports_offset, (const char *)data + h->symbols_offset, h->imports_count, h->imports_format};

    int file = open(path, O_RDONLY | O_CLOEXEC); struct stat st;
    if (file < 0) return false;
    const uint8_t *raw = fstat(file, &st) ? MAP_FAILED : mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, file, 0);
    close(file);
    if (raw == MAP_FAILED) return false;
    const struct dyld_chained_starts_in_image *image = (const void *)(data + h->starts_offset);
    bool ok = !memcmp(raw, header, sizeof *header);             // the same file, and not one with several parts
    for (uint32_t s = 0; ok && s < image->seg_count && s < segmentCount; s++) {
        if (!image->seg_info_offset[s]) continue;
        const struct dyld_chained_starts_in_segment *starts = (const void *)((const uint8_t *)image + image->seg_info_offset[s]);
        if (starts->pointer_format != DYLD_CHAINED_PTR_64 && starts->pointer_format != DYLD_CHAINED_PTR_64_OFFSET) continue;
        for (uint32_t p = 0; p < starts->page_count; p++) {
            if (starts->page_start[p] == DYLD_CHAINED_PTR_START_NONE || starts->page_start[p] & DYLD_CHAINED_PTR_START_MULTI) continue;
            uint64_t at = (uint64_t)p * starts->page_size + starts->page_start[p];
            for (;;) {
                if (at + 8 > segments[s]->filesize || segments[s]->fileoff + at + 8 > (uint64_t)st.st_size) break;
                uint64_t value; memcpy(&value, raw + segments[s]->fileoff + at, 8);
                void **place = (void **)((uintptr_t)header + starts->segment_offset + at);
                uint32_t import = value & 0xffffff;
                if (value >> 63 && import < in->count) block(place, import, value >> 24 & 0xff);
                uint64_t next = value >> 51 & 0xfff;
                if (!next) break;
                at += next * 4;
            }
        }
    }
    munmap((void *)raw, (size_t)st.st_size);
    return ok;
}

extern const char *jbroot(const char *path);
static void *standIns(void) {
    static void *library; static bool tried;
    if (!tried) { tried = true; library = dlopen(jbroot("/usr/lib/encore-rhfix/EncoreStandIns.dylib"), RTLD_NOW | RTLD_LOCAL); }
    return library;
}

// iOS 16.0's search for the paragraph around a text stops the app for a line break at the very beginning, among others (standins/Paragraph.c).
// It has no exported name either.
static const char *mendParagraphs(const struct mach_header_64 *foundation) {
    static const uint8_t build[16] = {0xaa, 0x92, 0xcd, 0x58, 0x56, 0x1a, 0x34, 0x14, 0x92, 0xf4, 0xb4, 0x12, 0x02, 0x98, 0xb3, 0x9a};   // 20A362, iPhone 14 Pro Max
    static const uint32_t place = 4444456;
    static const uint8_t begins[16] = {0x7f, 0x23, 0x03, 0xd5, 0xff, 0x43, 0x04, 0xd1, 0xfc, 0x6f, 0x0b, 0xa9, 0xfa, 0x67, 0x0c, 0xa9};
    const struct load_command *c = (const void *)(foundation + 1);
    for (uint32_t i = 0; i < foundation->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd != LC_UUID || memcmp(((const struct uuid_command *)c)->uuid, build, 16)) continue;
        char *at = (char *)foundation + place; void *mended = standIns() ? dlsym(standIns(), "encoreParagraph") : NULL;
        if (!mended || memcmp(at, begins, 16)) return "not mended";
        void *original = NULL;
        MSHookFunction(at, mended, &original);
        return original ? "mended" : "not mended";
    }
    return "not needed or unknown";
}

// Functions of this iOS that may stop the app, and what the app gets instead (standins/TextStyle160.swift).
static const char *const kReplaced[][2] = {
    {"_$s10Foundation19AttributedSubstringV13setAttributesyyAA18AttributeContainerVF", "encoreSubstringSet"},
    {"_$s10Foundation19AttributedSubstringV15mergeAttributes_0D6PolicyyAA18AttributeContainerV_AA0B6StringV0g5MergeF0OtF", "encoreSubstringMerge"},
    {"_$s10Foundation19AttributedSubstringV17replaceAttributes_4withyAA18AttributeContainerV_AGtF", "encoreSubstringReplace"},
    {"_$s10Foundation16AttributedStringV13setAttributesyyAA18AttributeContainerVF", "encoreStringSet"},
    {"_$s10Foundation16AttributedStringV15mergeAttributes_0D6PolicyyAA18AttributeContainerV_AC0g5MergeF0OtF", "encoreStringMerge"},
    {"_$s10Foundation16AttributedStringV17replaceAttributes_4withyAA18AttributeContainerV_AGtF", "encoreStringReplace"},
    {"_$s10Foundation24AttributedStringProtocolPAAE17settingAttributesyAA0bC0VAA18AttributeContainerVF", "encoreSetting"},
    {"_$s10Foundation24AttributedStringProtocolPAAE17mergingAttributes_11mergePolicyAA0bC0VAA18AttributeContainerV_AG0i5MergeH0OtF", "encoreMerging"},
    {"_$s10Foundation24AttributedStringProtocolPAAE19replacingAttributes_4withAA0bC0VAA18AttributeContainerV_AItF", "encoreReplacing"},
};
static void *replacementFor(const char *name, void *original) {
    if (!strncmp(name, "_swift_get", 10)) return encoreGenericsGuard(name, original);
    if (strncmp(name, "_$s10Foundation", 15)) return NULL;
    for (size_t i = 0; i < sizeof kReplaced / sizeof *kReplaced; i++)
        if (!strcmp(name, kReplaced[i][0])) return standIns() ? dlsym(standIns(), kReplaced[i][1]) : NULL;
    return NULL;
}

static int compareNames(const void *a, const void *b) { return strcmp(*(const char *const *)a, *(const char *const *)b); }

// Fills what the stand-ins have, replaces what kReplaced lists, and lists what stays missing. Returns how many places were filled.
static int supply(const struct mach_header_64 *header, const char *path, int report, int *replaced) {
    enum { Unseen, Missing, Present };
    __block struct Imports in; __block int filled = 0, changed = 0; __block uint8_t *known = NULL; __block void **values = NULL;
    __block vm_address_t open = 0;
    // Pages of __DATA_CONST are read-only by now.
    void (^close)(void) = ^{ if (open) vm_protect(mach_task_self(), open, vm_page_size, false, VM_PROT_READ); open = 0; };
    bool ok = eachImport(header, path, &in, ^(void **place, uint32_t import, uint64_t addend) {
        if (!known) { known = calloc(in.count, 1); values = calloc(in.count, sizeof *values); if (!known || !values) return; }
        if (known[import] == Unseen) {
            const char *name = importName(&in, import);
            known[import] = *place ? Present : Missing;
            if (*place) values[import] = replacementFor(name, *place);
            else if (!strncmp(name, "_$s", 3) && standIns()) values[import] = dlsym(standIns(), name + 1);
        }
        if (!values[import]) return;
        vm_address_t page = (vm_address_t)place & ~(vm_address_t)(vm_page_size - 1);
        if (page != open) {
            close();
            vm_address_t region = page; vm_size_t size = 0; vm_region_basic_info_data_64_t info;
            mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64; mach_port_t object;
            if (vm_region_64(mach_task_self(), &region, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &object) != KERN_SUCCESS) return;
            if (!(info.protection & VM_PROT_WRITE)) {
                if (vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) return;
                open = page;
            }
        }
        *place = (char *)values[import] + addend; if (known[import] == Missing) filled++; else changed++;
    });
    close();
    if (report >= 0) {
        const char *slash = strrchr(path, '/');
        dprintf(report, "\n%s: %d filled, %d replaced%s\n", slash ? slash + 1 : path, filled, changed, ok ? "" : ", imports not readable");
        const char **names = known ? malloc(in.count * sizeof *names) : NULL; size_t n = 0;
        for (uint32_t i = 0; names && i < in.count; i++) if (known[i] == Missing && !values[i]) names[n++] = importName(&in, i);
        if (names) qsort(names, n, sizeof *names, compareNames);
        for (size_t i = 0; i < n; i++) dprintf(report, "%s\n", names[i]);
        free(names);
    }
    free(known); free(values);
    *replaced += changed;
    return filled;
}

static bool endsWith(const char *path, const char *end) {
    size_t length = path ? strlen(path) : 0, tail = strlen(end);
    return length >= tail && !strcmp(path + length - tail, end);
}

// Runs before the app's own libraries start: tweaks are loaded by a library that comes first.
__attribute__((constructor)) static void start(void) {
    const struct mach_header_64 *encore = NULL, *regex = NULL, *foundation = NULL; const char *program = NULL;
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *path = _dyld_get_image_name(i); const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
        if (!header || !path) continue;
        if (header->filetype == MH_EXECUTE) program = path;
        if (endsWith(path, "/EncoreApps16.dylib")) encore = header;
        if (endsWith(path, "/libswift_StringProcessing.dylib")) regex = header;
        if (endsWith(path, "/Foundation.framework/Foundation")) foundation = header;
    }
    if (!encore || !program) return;
    systemRemap = vm_remap;
    void *original = NULL;
    int changed = rebind(encore, "_vm_remap", (void *)replacePage, &original);
    if (original) systemRemap = (Remap)original;
    const char *literal = regex ? mendLiteral(regex) : "library not loaded", *names = mendNames();
    const char *paragraphs = foundation ? mendParagraphs(foundation) : "library not loaded";

    int report = -1; const char *home = getenv("HOME");
    if (home) {
        char path[1024], build[64] = ""; size_t size = sizeof build;
        sysctlbyname("kern.osversion", build, &size, NULL, 0);
        // Swift says why it stops an app on the error output, and crash reports leave it out.
        snprintf(path, sizeof path, "%s/Library/Caches/encore-rhfix-errors.txt", home);
        int errors = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND | O_CLOEXEC, 0644);
        if (errors >= 0) { dup2(errors, STDERR_FILENO); close(errors); }
        snprintf(path, sizeof path, "%s/Library/Caches/encore-rhfix.txt", home);
        report = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (report >= 0) dprintf(report, "EncoreRHFix 0.8.0 on %s: pages %d, literal %s, class names %s, paragraphs %s\n", build, changed, literal, names, paragraphs);
    }
    char types[1024]; const struct mach_header_64 *main = (const void *)_dyld_get_image_header(0);
    for (uint32_t i = 0; i < count; i++) if (_dyld_get_image_name(i) == program) main = (const void *)_dyld_get_image_header(i);
    if (home) snprintf(types, sizeof types, "%s/Library/Caches/encore-rhfix-types.txt", home);
    encoreGenericsStart(main, home ? types : NULL);
    if (home) snprintf(types, sizeof types, "%s/Library/Caches", home);
    encoreScreensStart(home ? types : NULL);
    // The app's own images: those next to its program, EncoreApps16 included.
    const char *slash = strrchr(program, '/'); size_t folder = slash ? (size_t)(slash - program) + 1 : 0;
    int filled = 0, replaced = 0;
    for (uint32_t i = 0; folder && i < count; i++) {
        const char *path = _dyld_get_image_name(i); const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
        if (!header || !path || header->magic != MH_MAGIC_64) continue;
        if (header == encore || !strncmp(path, program, folder)) filled += supply(header, path, report, &replaced);
    }
    if (report >= 0) { const char *why = standIns() ? "loaded" : dlerror(); dprintf(report, "\nstand-ins %s, %d places filled, %d replaced\n", why ? why : "not loaded", filled, replaced); close(report); }
    os_log(OS_LOG_DEFAULT, "EncoreRHFix 0.8.0: pages %d, literal %{public}s, class names %{public}s, paragraphs %{public}s, filled %d, replaced %d", changed, literal, names, paragraphs, filled, replaced);
}
