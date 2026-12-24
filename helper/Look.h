#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
// Looks into an app's program on disk, to say what a piece of its code refers to.
struct Look { const uint8_t *file; size_t size; uint64_t base; const uint8_t *fixups; };
bool lookOpen(struct Look *look, const char *path);
void lookClose(struct Look *look);
const uint8_t *lookAt(const struct Look *look, uint64_t offset, size_t size);          // offsets are from the start of the image in memory
bool lookName(const struct Look *look, uint64_t offset, char *name, size_t size);       // what is there: an import, a type, a text
typedef void (*LookFound)(void *context, uint64_t at, uint64_t target, const char *name);
void lookReferences(const struct Look *look, uint64_t from, uint64_t to, LookFound found, void *context);
