#include <stdbool.h>
#ifdef __APPLE__
#include <objc/runtime.h>
#endif
// A name for a generic Swift class, to be freed. *iosCan: whether iOS 16.0 can name it itself.
char *encoreClassName(const void *type, bool *iosCan);
