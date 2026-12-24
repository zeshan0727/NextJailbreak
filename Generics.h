#include <stdbool.h>
#include <stddef.h>
struct Response { const void *type; size_t state; };
typedef struct Response (*GenericMetadata)(size_t request, const void *const *arguments, const void *description);
typedef struct Response (*GenericMetadata4)(size_t request, const void *const *arguments, const void *descriptor, unsigned index);
typedef const void *(*Conformance)(const void *const *arguments, const void *descriptor, unsigned index);
typedef const void *(*WitnessTable)(const void *conformance, const void *type, const void *const *arguments);
typedef const void *(*Conforms)(const void *type, const void *protocol);
struct Empties { const void *view, *viewTable, *viewProtocol, *modifier, *modifierTable, *modifierProtocol; Conforms conforms; };
// Notes go to the file at `path`; places in them are counted from `image`, the app's program.
void encoreGenericsStart(const void *image, const char *path);
// What the app gets instead of an import of this name, or NULL.
void *encoreGenericsGuard(const char *name, void *original);
