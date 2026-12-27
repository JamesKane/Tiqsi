/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqAttributes.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __FreeBSD__
#include <sys/extattr.h>

ssize_t TqAttributeGet(const char *path, const char *name, void *value, size_t size) {
    ssize_t length = extattr_get_link(path, EXTATTR_NAMESPACE_USER, name, NULL, 0);
    return length < 0 || !value || (size_t)length > size ? length : extattr_get_link(path, EXTATTR_NAMESPACE_USER, name, value, size);
}
int TqAttributeSet(const char *path, const char *name, const void *value, size_t size) {
    return extattr_set_link(path, EXTATTR_NAMESPACE_USER, name, value, size) < 0 ? -1 : 0;
}
int TqAttributeRemove(const char *path, const char *name) { return extattr_delete_link(path, EXTATTR_NAMESPACE_USER, name); }

/* The system gives a byte with the length, then the name. */
char *TqAttributeNames(const char *path, size_t *size) {
    ssize_t length = extattr_list_link(path, EXTATTR_NAMESPACE_USER, NULL, 0);
    uint8_t *names = length < 0 ? NULL : malloc((size_t)length + 1);
    if (!names || (length = extattr_list_link(path, EXTATTR_NAMESPACE_USER, names, (size_t)length)) < 0) {
        free(names);
        return NULL;
    }
    for (ssize_t at = 0; at < length;) {
        size_t count = names[at];
        if (at + 1 + (ssize_t)count > length)
            break;
        memmove(names + at, names + at + 1, count);
        names[at + (ssize_t)count] = 0;
        at += 1 + (ssize_t)count;
    }
    *size = (size_t)length;
    return (char *)names;
}

#else
#include <sys/xattr.h>

#ifdef __APPLE__
ssize_t TqAttributeGet(const char *path, const char *name, void *value, size_t size) {
    ssize_t length = getxattr(path, name, NULL, 0, 0, XATTR_NOFOLLOW);
    return length < 0 || !value || (size_t)length > size ? length : getxattr(path, name, value, size, 0, XATTR_NOFOLLOW);
}
int TqAttributeSet(const char *path, const char *name, const void *value, size_t size) {
    return setxattr(path, name, value, size, 0, XATTR_NOFOLLOW);
}
int TqAttributeRemove(const char *path, const char *name) { return removexattr(path, name, XATTR_NOFOLLOW); }
char *TqAttributeNames(const char *path, size_t *size) {
    ssize_t length = listxattr(path, NULL, 0, XATTR_NOFOLLOW);
    char *names = length < 0 ? NULL : malloc((size_t)length + 1);
    if (!names || (length = listxattr(path, names, (size_t)length, XATTR_NOFOLLOW)) < 0) {
        free(names);
        return NULL;
    }
    *size = (size_t)length;
    return names;
}
#else
/* A user's attributes begin with "user.", which is not shown. */
static bool full(char room[256], const char *name) {
    errno = ERANGE;
    return snprintf(room, 256, "user.%s", name) < 256;
}
ssize_t TqAttributeGet(const char *path, const char *name, void *value, size_t size) {
    char whole[256];
    ssize_t length = full(whole, name) ? lgetxattr(path, whole, NULL, 0) : -1;
    return length < 0 || !value || (size_t)length > size ? length : lgetxattr(path, whole, value, size);
}
int TqAttributeSet(const char *path, const char *name, const void *value, size_t size) {
    char whole[256];
    return full(whole, name) ? lsetxattr(path, whole, value, size, 0) : -1;
}
int TqAttributeRemove(const char *path, const char *name) {
    char whole[256];
    return full(whole, name) ? lremovexattr(path, whole) : -1;
}
char *TqAttributeNames(const char *path, size_t *size) {
    ssize_t length = llistxattr(path, NULL, 0);
    char *names = length < 0 ? NULL : malloc((size_t)length + 1);
    if (!names || (length = llistxattr(path, names, (size_t)length)) < 0) {
        free(names);
        return NULL;
    }
    size_t kept = 0;
    for (ssize_t at = 0; at < length;) {
        size_t count = strlen(names + at) + 1;
        if (!strncmp(names + at, "user.", 5)) {
            memmove(names + kept, names + at + 5, count - 5);
            kept += count - 5;
        }
        at += (ssize_t)count;
    }
    *size = kept;
    return names;
}
#endif
#endif
