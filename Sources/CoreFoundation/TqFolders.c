/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqFolders.h"

#include <errno.h>
#include <limits.h>
#include <pwd.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

CFStringRef TqUserCopy(const char *name, TqUserField field) {
    struct passwd entry, *found = NULL;
    char *room = NULL;
    int error;
    size_t size = 1024;
    do {
        free(room);
        room = malloc(size *= 2);
        if (!room)
            return NULL;
        error = name ? getpwnam_r(name, &entry, room, size, &found) : getpwuid_r(getuid(), &entry, room, size, &found);
    } while (error == ERANGE && size < 1 << 20);
    CFStringRef result = NULL;
    if (!error && found) {
        char *text = field == TqUserName ? found->pw_name : field == TqUserHome ? found->pw_dir : found->pw_gecos;
        if (text && field == TqUserFullName)
            text[strcspn(text, ",")] = 0; /* an office and telephone numbers follow */
        if (text)
            result = CFStringCreateWithFileSystemRepresentation(NULL, text);
    }
    free(room);
    return result;
}

static CFStringRef folder_of(const char *variable) {
    const char *path = getenv(variable);
    return path && *path == '/' ? CFStringCreateWithFileSystemRepresentation(NULL, path) : NULL;
}

CFStringRef TqHomeFolderCopy(void) {
    CFStringRef home = folder_of("CFFIXED_USER_HOME");
#ifndef __APPLE__ /* a Mac does not ask HOME */
    if (!home)
        home = folder_of("HOME");
#endif
    if (!home)
        home = TqUserCopy(NULL, TqUserHome);
    return home ? home : CFRetain(CFSTR("/"));
}

CFStringRef TqTemporaryFolderCopy(void) {
    CFStringRef folder = NULL;
#ifdef _CS_DARWIN_USER_TEMP_DIR
    char path[PATH_MAX];
    size_t size = confstr(_CS_DARWIN_USER_TEMP_DIR, path, sizeof path);
    if (size > 0 && size <= sizeof path)
        folder = CFStringCreateWithFileSystemRepresentation(NULL, path);
#endif
    if (!folder)
        folder = folder_of("TMPDIR");
    if (!folder)
        return CFRetain(CFSTR("/tmp/"));
    if (!CFStringHasSuffix(folder, CFSTR("/"))) {
        CFStringRef whole = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@/"), folder);
        CFRelease(folder);
        folder = whole;
    }
    return folder;
}
