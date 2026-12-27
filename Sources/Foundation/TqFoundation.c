/* SPDX-License-Identifier: BSD-2-Clause */
#include "../CoreFoundation/TqVersion.h"
#include <CoreFoundation/CFBase.h>
#include <sys/mman.h>

extern const char TQ_VERSION_SYMBOL;

/* Ties this library to the CoreFoundation of its own version. */
__attribute__((used)) static const char *const TqVersionNeeded = &TQ_VERSION_SYMBOL;

/* As macOS 15 answers (docs/lld/by-name.md §5). */
extern __attribute__((visibility("default"))) const double NSFoundationVersionNumber;
const double NSFoundationVersionNumber = 3423;

/* Whole pages of zeroes, which no allocator sees. */
__attribute__((visibility("default"))) void *NSAllocateMemoryPages(unsigned long bytes);
__attribute__((visibility("default"))) void NSDeallocateMemoryPages(void *pages, unsigned long bytes);
void *NSAllocateMemoryPages(unsigned long bytes) {
    void *pages = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    return pages == MAP_FAILED ? NULL : pages;
}
void NSDeallocateMemoryPages(void *pages, unsigned long bytes) { munmap(pages, bytes); }
