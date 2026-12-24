// On a Mac: a library with Encore's own writeImage, edited pages that also hold running code, with and without the fix.
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>
static int (*work)(int); static volatile bool stop; static volatile long rounds;
static void *spin(void *) { long n = 0; while (!stop) { if (work(3) != 10) _exit(9); n++; } __sync_fetch_and_add(&rounds, n); return nullptr; }
int main(int argc, char **argv) {
  void *library = dlopen(argv[1], RTLD_NOW); if (!library) { puts(dlerror()); return 1; }
  if (argc > 2 && !dlopen(argv[2], RTLD_NOW)) { puts(dlerror()); return 1; }
  work = (int (*)(int))dlsym(library, "work");
  auto change = (void (*)(int))dlsym(library, "change"); auto value = (int (*)())dlsym(library, "value");
  pthread_t t[4]; for (auto &p : t) pthread_create(&p, nullptr, spin, nullptr);
  for (int i = 1; i <= 300; i++) { change(i); if (value() != i) { printf("wrong value %d at %d\n", value(), i); return 2; } usleep(50); }
  stop = true; for (auto &p : t) pthread_join(p, nullptr);
  printf("300 edits right, %ld calls on the same page meanwhile\n", rounds); return 0;
}
