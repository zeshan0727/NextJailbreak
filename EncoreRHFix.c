// EncoreRHFix: lets Encore Lite's library edit read-only pages of an app on A12 and newer chips.
//
// EncoreApps16 (writeImage in scripts/modern/swiftrt/proto/packs.cpp) corrects Swift records inside an app's __TEXT segment. It
// prepares a changed copy of the page and calls vm_remap to put it over the original. From the A12 on, iOS marks executable
// mappings as permanent: vm_map_delete leaves them where they are, and vm_remap ends with KERN_NO_SPACE. Encore stops the app then.
// vm_protect with VM_PROT_COPY is the one call that may replace such a page (vmkf_remap_prot_copy), and what ElleKit uses.
//
// This takes the place of vm_remap for EncoreApps16 only, by changing its import.
//
// It also mends a mistake of iOS 16.0: see skipEmptyLiteral.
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

// ---------------------------------------------------------------------------------------------------- report

// Names this iOS lacks and Encore has nothing for: calling one ends the app. Many are never called. `encore-rhfix report` prints the file.
static void listMissing(int file, const struct mach_header_64 *header, const char *title) {
    const struct symtab_command *symbols = NULL; const struct dysymtab_command *dynamic = NULL; const struct segment_command_64 *linkedit = NULL;
    const struct load_command *c = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd == LC_SYMTAB) symbols = (const void *)c;
        if (c->cmd == LC_DYSYMTAB) dynamic = (const void *)c;
        if (c->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)c)->segname, SEG_LINKEDIT)) linkedit = (const void *)c;
    }
    if (!symbols || !dynamic || !linkedit) return;
    const char *base = (const char *)(linkedit->vmaddr - linkedit->fileoff + slideOf(header)), *strings = base + symbols->stroff;
    const struct nlist_64 *list = (const void *)(base + symbols->symoff);
    const uint32_t *indirect = (const void *)(base + dynamic->indirectsymoff);
    dprintf(file, "\n%s\n", title);
    eachSection(header, ^(const struct segment_command_64 *segment, const struct section_64 *section, intptr_t slide) {
        (void)segment;
        uint32_t type = section->flags & SECTION_TYPE;
        if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS) return;
        void *const *pointers = (void *const *)(section->addr + slide);
        for (uint32_t i = 0; i < section->size / sizeof(void *) && section->reserved1 + i < dynamic->nindirectsyms; i++) {
            uint32_t index = indirect[section->reserved1 + i];
            if (pointers[i] || index & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) || index >= symbols->nsyms) continue;
            dprintf(file, "%s\n", strings + list[index].n_un.n_strx);
        }
    });
}

static bool endsWith(const char *path, const char *end) {
    size_t length = path ? strlen(path) : 0, tail = strlen(end);
    return length >= tail && !strcmp(path + length - tail, end);
}

// Runs before the app's own libraries start: tweaks are loaded by a library that comes first.
__attribute__((constructor)) static void start(void) {
    const struct mach_header_64 *encore = NULL, *regex = NULL, *program = NULL;
    for (uint32_t i = 0, n = _dyld_image_count(); i < n; i++) {
        const char *path = _dyld_get_image_name(i); const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
        if (!header) continue;
        if (header->filetype == MH_EXECUTE) program = header;
        if (endsWith(path, "/EncoreApps16.dylib")) encore = header;
        if (endsWith(path, "/libswift_StringProcessing.dylib")) regex = header;
    }
    if (!encore) return;
    systemRemap = vm_remap;
    void *original = NULL;
    int changed = rebind(encore, "_vm_remap", (void *)replacePage, &original);
    if (original) systemRemap = (Remap)original;
    const char *literal = regex ? mendLiteral(regex) : "library not loaded";
    os_log(OS_LOG_DEFAULT, "EncoreRHFix 0.2.0: pages %d, literal %{public}s", changed, literal);

    const char *home = getenv("HOME"); char path[1024], build[64] = ""; size_t size = sizeof build;
    if (!home || !program) return;
    sysctlbyname("kern.osversion", build, &size, NULL, 0);
    snprintf(path, sizeof path, "%s/Library/Caches/encore-rhfix.txt", home);
    int file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (file < 0) return;
    dprintf(file, "EncoreRHFix 0.2.0 on %s: pages %d, literal %s\n", build, changed, literal);
    listMissing(file, encore, "missing in EncoreApps16:");
    listMissing(file, program, "missing in the app:");
    close(file);
}
