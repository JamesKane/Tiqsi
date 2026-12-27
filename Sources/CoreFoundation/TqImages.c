/* SPDX-License-Identifier: BSD-2-Clause */
/* The files of code of this process, and what a file of code is for (docs/lld/bundles.md §5). */
#include <dlfcn.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#else
#include <link.h>
#endif

#include "TqBundle.h"
#include "TqSystem.h"

bool TqImageIsLoaded(const char *path) {
    void *handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL | RTLD_NOLOAD);
    if (handle)
        dlclose(handle);
    return handle;
}

static bool real(const char *path, char result[PATH_MAX]) {
    if (*path != '/') { /* the program, by the name that it was started with */
        CFStringRef own = TqExecutablePathCopy();
        bool found = own && CFStringGetFileSystemRepresentation(own, result, PATH_MAX);
        if (own)
            CFRelease(own);
        return found;
    }
    if (!realpath(path, result)) /* on a Mac, a library that is in the shared cache alone */
        strlcpy(result, path, PATH_MAX);
    return true;
}
bool TqImageOf(const void *address, char path[PATH_MAX]) {
    Dl_info info;
    return dladdr(address, &info) && info.dli_fname && real(info.dli_fname, path);
}

int32_t TqOwnArchitecture(void) {
#ifdef __aarch64__
    return kCFBundleExecutableArchitectureARM64;
#else
    return kCFBundleExecutableArchitectureX86_64;
#endif
}

static uint32_t number(const uint8_t *at, int size, bool big) {
    uint32_t result = 0;
    for (int i = 0; i < size; i++)
        result |= (uint32_t)at[i] << 8 * (big ? size - 1 - i : i);
    return result;
}
int TqImageArchitectures(const char *path, int32_t list[], int room) {
    uint8_t head[4096];
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0)
        return -1;
    ssize_t length = read(file, head, sizeof head);
    close(file);
    if (length < 20 || room < 1)
        return -1;
    if (!memcmp(head, "\177ELF", 4)) {
        uint32_t machine = number(head + 18, 2, head[5] == 2);
        list[0] = machine == 62    ? kCFBundleExecutableArchitectureX86_64
                  : machine == 183 ? kCFBundleExecutableArchitectureARM64
                  : machine == 3   ? kCFBundleExecutableArchitectureI386
                                   : 0;
        return list[0] != 0;
    }
    uint32_t magic = number(head, 4, true);
    if (magic == 0xcafebabe || magic == 0xcafebabf) { /* several files in one; a Java class has a greater number here */
        uint32_t count = number(head + 4, 4, true);
        size_t size = magic == 0xcafebabe ? 20 : 32;
        if (count > 40)
            return -1;
        int found = 0;
        for (uint32_t i = 0; i < count && 8 + (i + 1) * size <= (size_t)length && found < room; i++)
            list[found++] = (int32_t)number(head + 8 + i * size, 4, true);
        return found;
    }
    bool big = magic == 0xfeedface || magic == 0xfeedfacf;
    if (!big && magic != 0xcefaedfe && magic != 0xcffaedfe)
        return -1;
    list[0] = (int32_t)number(head + 4, 4, big);
    return 1;
}

#ifdef __APPLE__
void TqImagesEach(void (*visit)(const char *path, void *context), void *context) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path)
            visit(path, context);
    }
}
#else
typedef struct {
    void (*visit)(const char *, void *);
    void *context;
} Visit;
static int each(struct dl_phdr_info *info, size_t size, void *context) {
    Visit *visit = context;
    (void)size;
    if (info->dlpi_name && *info->dlpi_name == '/')
        visit->visit(info->dlpi_name, visit->context);
    return 0;
}
void TqImagesEach(void (*visit)(const char *path, void *context), void *context) {
    Visit both = {visit, context};
    dl_iterate_phdr(each, &both);
}
#endif
