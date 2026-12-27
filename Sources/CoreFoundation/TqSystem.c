/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqSystem.h"

#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <unistd.h>
#ifdef __APPLE__
#include <crt_externs.h>
#include <mach-o/dyld.h>
#include <sys/sysctl.h>
#include <uuid/uuid.h>
#elif defined(__FreeBSD__)
#include <sys/sysctl.h>
#endif

#include "TqFiles.h"

const CFStringRef _kCFSystemVersionProductNameKey = CFSTR("ProductName");
const CFStringRef _kCFSystemVersionProductVersionKey = CFSTR("ProductVersion");
const CFStringRef _kCFSystemVersionProductVersionExtraKey = CFSTR("ProductVersionExtra");
const CFStringRef _kCFSystemVersionBuildVersionKey = CFSTR("ProductBuildVersion");

static void put(CFMutableArrayRef list, const char *bytes) {
    CFStringRef text = CFStringCreateWithCString(NULL, bytes, kCFStringEncodingUTF8);
    if (!text) /* no UTF-8: each byte is a character, so that nothing is lost */
        text = CFStringCreateWithCString(NULL, bytes, kCFStringEncodingISOLatin1);
    CFArrayAppendValue(list, text);
    CFRelease(text);
}

CFArrayRef TqArgumentsCopy(void) {
    CFMutableArrayRef list = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
#ifdef __APPLE__
    char **arguments = *_NSGetArgv();
    for (int i = 0; i < *_NSGetArgc(); i++)
        put(list, arguments[i]);
#else
    char *bytes = NULL;
    size_t length = 0;
    CFDataRef data = NULL;
#ifdef __FreeBSD__
    int name[] = {CTL_KERN, KERN_PROC, KERN_PROC_ARGS, -1};
    if (sysctl(name, 4, NULL, &length, NULL, 0) || !(bytes = malloc(length)) || sysctl(name, 4, bytes, &length, NULL, 0))
        length = 0;
#else
    data = TqFileCopyData("/proc/self/cmdline");
    length = data ? (size_t)CFDataGetLength(data) : 0;
    if (length) {
        bytes = malloc(length);
        memcpy(bytes, CFDataGetBytePtr(data), length);
    }
#endif
    if (length)
        bytes[length - 1] = 0;
    for (size_t at = 0; at < length; at += strlen(bytes + at) + 1)
        put(list, bytes + at);
    free(bytes);
    if (data)
        CFRelease(data);
#endif
    return list;
}

CFStringRef TqProcessNameCopy(void) {
#ifdef __linux__
    const char *name = program_invocation_short_name;
#else
    const char *name = getprogname();
#endif
    return CFStringCreateWithFileSystemRepresentation(NULL, name ? name : "");
}

CFStringRef TqExecutablePathCopy(void) {
    char path[PATH_MAX], real[PATH_MAX];
#ifdef __APPLE__
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size))
        return NULL;
#elif defined(__FreeBSD__)
    int name[] = {CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, -1};
    size_t size = sizeof path;
    if (sysctl(name, 4, path, &size, NULL, 0))
        return NULL;
#else
    ssize_t size = readlink("/proc/self/exe", path, sizeof path - 1);
    if (size < 0)
        return NULL;
    path[size] = 0;
#endif
    return CFStringCreateWithFileSystemRepresentation(NULL, realpath(path, real) ? real : path);
}

CFStringRef TqHostNumberCopy(void) {
    char text[64] = "00000000-0000-0000-0000-000000000000";
#ifdef __APPLE__
    uuid_t number;
    struct timespec wait = {1, 0};
    if (gethostuuid(number, &wait) == 0)
        uuid_unparse_upper(number, text);
#elif defined(__FreeBSD__)
    size_t size = sizeof text;
    sysctlbyname("kern.hostuuid", text, &size, NULL, 0);
#else
    CFDataRef data = TqFileCopyData("/etc/machine-id");
    if (data && CFDataGetLength(data) >= 32)
        snprintf(text, sizeof text, "%.32s", (const char *)CFDataGetBytePtr(data));
    if (data)
        CFRelease(data);
#endif
    return CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
}

CFDictionaryRef _CFCopySystemVersionDictionary(void) {
#ifdef __APPLE__
    CFDataRef data = TqFileCopyData("/System/Library/CoreServices/SystemVersion.plist");
    CFPropertyListRef list = data ? CFPropertyListCreateWithData(NULL, data, 0, NULL, NULL) : NULL;
    if (data)
        CFRelease(data);
    if (list && CFGetTypeID(list) == CFDictionaryGetTypeID())
        return list;
    if (list)
        CFRelease(list);
#endif
    /* 15.0-RELEASE-p1: the version, and what else there is */
    struct utsname system;
    if (uname(&system) < 0)
        return NULL;
    char version[sizeof system.release];
    size_t digits = strspn(system.release, "0123456789.");
    memcpy(version, system.release, digits);
    version[digits] = 0;
    CFStringRef keys[] = {_kCFSystemVersionProductNameKey, _kCFSystemVersionProductVersionKey, _kCFSystemVersionBuildVersionKey};
    CFStringRef values[] = {CFStringCreateWithCString(NULL, system.sysname, kCFStringEncodingUTF8),
                            CFStringCreateWithCString(NULL, version, kCFStringEncodingUTF8),
                            CFStringCreateWithCString(NULL, system.release, kCFStringEncodingUTF8)};
    CFDictionaryRef result = CFDictionaryCreate(NULL, (const void **)keys, (const void **)values, 3, &kCFTypeDictionaryKeyCallBacks,
                                                &kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < 3; i++)
        CFRelease(values[i]);
    return result;
}
