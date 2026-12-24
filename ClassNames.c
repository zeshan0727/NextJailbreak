// Names for generic Swift classes that iOS 16.0 stops the app over.
//
// Swift names such a class only when somebody asks (NSStringFromClass), with an old spelling: _TtGC7SwiftUI14_UIHostingViewV6Claude4Home_.
// For a type argument that it cannot find out, the runtime of iOS 16.0 puts a tuple with an empty list in its place
// (_buildDemanglingForNominalType), and the old spelling then reads the first item of the empty list (Remangler::mangleTuple): a read at
// address 0. That is certain for types that take any number of arguments (Swift 5.9), which this runtime does not know.
//
// This goes over the type first. If iOS can spell it, iOS does, and the name is as always. Otherwise the name is made here: the same
// spelling where possible, and the class's address at the end, because the Objective-C runtime also finds classes by these names.
//
// The layouts are Swift's stable ABI (include/swift/ABI/Metadata.h).
#include "ClassNames.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { Struct = 0x200, Enum = 0x201, Optional = 0x202, ForeignClass = 0x203, Tuple = 0x301, Function = 0x302, Existential = 0x303, Metatype = 0x304,
       ObjCClass = 0x305, ExistentialMetatype = 0x306, LastKind = 0x7ff };
enum { InModule = 0, InExtension = 1, InAnonymous = 2, IsProtocol = 3, IsClass = 16, IsStruct = 17, IsEnum = 18 };
enum { kDeepest = 400, kLongest = 32768 };

struct Text { char *text; size_t length, room; bool trouble; };

static void add(struct Text *t, const char *s, size_t n) {
    if (t->length + n > kLongest) return;
    if (t->length + n + 1 > t->room) {
        size_t room = (t->length + n + 1) * 2; char *bigger = realloc(t->text, room);
        if (!bigger) return;
        t->text = bigger; t->room = room;
    }
    memcpy(t->text + t->length, s, n); t->length += n; t->text[t->length] = 0;
}
static void put(struct Text *t, const char *s) { add(t, s, strlen(s)); }
static void putName(struct Text *t, const char *s) {
    char count[24]; snprintf(count, sizeof count, "%zu", strlen(s));
    put(t, count); put(t, s);
}

static const void *relative(const int32_t *field) { return *field ? (const char *)field + *field : NULL; }
static const void *relativeIndirect(const int32_t *field) {
    const char *at = (const char *)field + (*field & ~1);
    return !*field ? NULL : *field & 1 ? *(const void *const *)at : at;
}
static uint32_t kindOf(const uint32_t *context) { return context[0] & 0x1f; }
static const uint32_t *parentOf(const uint32_t *context) { return relativeIndirect((const int32_t *)context + 1); }
static const char *nameOf(const uint32_t *context) { const char *n = relative((const int32_t *)context + 2); return n ? n : ""; }

// A module, or a type or protocol inside something, without type arguments.
static void place(struct Text *t, const uint32_t *context, int depth) {
    if (!context || depth > kDeepest) { t->trouble = true; return; }
    uint32_t kind = kindOf(context);
    if (kind == InModule) {
        const char *name = nameOf(context);
        if (!strcmp(name, "Swift")) put(t, "s"); else if (!strcmp(name, "__C")) put(t, "So"); else putName(t, name);
    } else if (kind == IsProtocol || kind == IsClass || kind == IsStruct || kind == IsEnum) {
        put(t, kind == IsClass ? "C" : kind == IsStruct ? "V" : kind == IsEnum ? "O" : "P");
        place(t, parentOf(context), depth + 1);
        putName(t, nameOf(context));
    } else place(t, parentOf(context), depth + 1);          // extensions and private places
}

static void spell(struct Text *t, const uintptr_t *type, int depth);

// `arguments`: where the type's arguments are, those it keeps (witness tables follow them).
static void nominal(struct Text *t, const uint32_t *descriptor, const uintptr_t *arguments, int depth) {
    if (!descriptor) { t->trouble = true; put(t, "T_"); return; }
    if (!(descriptor[0] & 0x80)) { place(t, descriptor, depth); return; }
    put(t, "G"); place(t, descriptor, depth);
    // Its own fields, then two offsets, then how many parameters there are, and a byte for each.
    const uint8_t *generic = (const uint8_t *)descriptor + (kindOf(descriptor) == IsClass ? 44 : 28) + 8;
    uint16_t count; memcpy(&count, generic, 2);
    const uint8_t *parameters = generic + 8;
    // Lists of types and numbers are newer than iOS 16. The lengths of lists come before all arguments, so none can be read then.
    bool plain = true;
    for (uint16_t i = 0; i < count; i++) if (parameters[i] & 0x3f) plain = false;
    for (uint16_t i = 0; i < count; i++) {
        // Not kept, because it follows from the others: iOS may fail to find it out.
        if (!plain || !(parameters[i] & 0x80)) { t->trouble = true; put(t, "T_"); continue; }
        spell(t, (const uintptr_t *)*arguments++, depth + 1);
    }
    put(t, "_");
}

enum { DataWord = 4, DescriptorWord = 8 };
static bool isSwift(const uintptr_t *type) { return type[DataWord] & 2; }

static void class(struct Text *t, const uintptr_t *type, int depth) {
    while (type && isSwift(type) && !type[DescriptorWord]) type = (const uintptr_t *)type[1];    // made at run time, by key-value observing for one
    if (!type || !isSwift(type)) { t->trouble = true; put(t, "T_"); return; }
    const uint32_t *descriptor = (const uint32_t *)type[DescriptorWord];
    const uint32_t flags = descriptor[0] >> 16;
    intptr_t offset;                                        // of the class's own members, in words
    if (flags & 1 << 13) {                                  // the superclass is in a library that may change
        const intptr_t *bounds = relative((const int32_t *)descriptor + 6);
        if (!bounds) { t->trouble = true; put(t, "T_"); return; }
        offset = *bounds / (intptr_t)sizeof(void *);
    } else offset = flags & 1 << 12 ? -(intptr_t)descriptor[6] : (intptr_t)descriptor[7] - (intptr_t)descriptor[8];
    nominal(t, descriptor, type + offset, depth);
}

static void protocol(struct Text *t, uintptr_t reference, int depth) {
    if (!(reference & ~(uintptr_t)1)) { t->trouble = true; return; }
    if (reference & 1) { put(t, "So"); putName(t, ((const char *const *)(reference & ~(uintptr_t)1))[1]); return; }
    const uint32_t *p = (const uint32_t *)reference;
    place(t, parentOf(p), depth + 1); putName(t, nameOf(p));
}

static void spell(struct Text *t, const uintptr_t *type, int depth) {
    if ((uintptr_t)type < 4096 || depth > kDeepest) { t->trouble = true; put(t, "T_"); return; }
    if (!type[0] || type[0] > LastKind) { class(t, type, depth); return; }
    switch (type[0]) {
        case Struct: case Enum: case Optional: nominal(t, (const uint32_t *)type[1], type + 2, depth); return;
        case ForeignClass: nominal(t, (const uint32_t *)type[1], NULL, depth); return;
        case Tuple:
            put(t, "T");
            for (uintptr_t i = 0; i < type[1]; i++) spell(t, (const uintptr_t *)type[3 + 2 * i], depth + 1);
            put(t, "_"); return;
        case Function: {
            uintptr_t count = type[1] & 0xffff;
            put(t, "F");
            if (count != 1) put(t, "T");
            for (uintptr_t i = 0; i < count; i++) spell(t, (const uintptr_t *)type[3 + i], depth + 1);
            if (count != 1) put(t, "_");
            spell(t, (const uintptr_t *)type[2], depth + 1); return;
        }
        case Existential: {
            uint32_t flags = (uint32_t)type[1], count = (uint32_t)(type[1] >> 32);
            const uintptr_t *protocols = type + 2;
            if (flags & 0x40000000) spell(t, (const uintptr_t *)*protocols++, depth + 1);
            put(t, "P");
            for (uint32_t i = 0; i < count; i++) protocol(t, protocols[i], depth);
            put(t, "_"); return;
        }
        case Metatype: put(t, "M"); spell(t, (const uintptr_t *)type[1], depth + 1); return;
        case ExistentialMetatype: put(t, "PM"); spell(t, (const uintptr_t *)type[1], depth + 1); return;
#ifdef __APPLE__
        case ObjCClass: put(t, "CSo"); putName(t, class_getName((Class)type[1])); return;
#endif
        default: t->trouble = true; put(t, "T_");           // newer than this list, or built in
    }
}

char *encoreClassName(const void *type, bool *iosCan) {
    struct Text t = {NULL, 0, 0, false};
    put(&t, "_Tt"); spell(&t, type, 0);
    *iosCan = !t.trouble;
    char address[32]; snprintf(address, sizeof address, "$%lx", (unsigned long)(uintptr_t)type);
    if (t.length + sizeof address > kLongest && t.text) { t.length = kLongest - sizeof address; t.text[t.length] = 0; }
    put(&t, address);
    return t.text;
}
