// EncoreRHFix: lets Encore Lite's library edit read-only pages of an app on A12 and newer chips.
//
// EncoreApps16 (writeImage in scripts/modern/swiftrt/proto/packs.cpp) corrects Swift records inside an app's __TEXT segment. It
// prepares a changed copy of the page and calls vm_remap to put it over the original. From the A12 on, iOS marks executable
// mappings as permanent: vm_map_delete leaves them where they are, and vm_remap ends with KERN_NO_SPACE. Encore stops the app then.
// vm_protect with VM_PROT_COPY is the one call that may replace such a page (vmkf_remap_prot_copy), and what ElleKit uses.
//
// This takes the place of vm_remap for EncoreApps16 only, by changing its import. Nothing else in the app is touched.
#include <dlfcn.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <os/log.h>
#include <stdbool.h>
#include <string.h>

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

// Runs before the app's own libraries start: tweaks are loaded by a library that comes first.
__attribute__((constructor)) static void start(void) {
    static const char kLibrary[] = "/EncoreApps16.dylib";
    systemRemap = vm_remap;
    for (uint32_t i = 0, n = _dyld_image_count(); i < n; i++) {
        const char *path = _dyld_get_image_name(i); size_t length = path ? strlen(path) : 0;
        if (length < sizeof kLibrary || strcmp(path + length - (sizeof kLibrary - 1), kLibrary)) continue;
        void *original = NULL;
        int changed = rebind((const struct mach_header_64 *)_dyld_get_image_header(i), "_vm_remap", (void *)replacePage, &original);
        if (original) systemRemap = (Remap)original;
        os_log(OS_LOG_DEFAULT, "EncoreRHFix: %{public}s: %d", changed ? "active" : "nothing to change", changed);
        return;
    }
}
