/* SPDX-License-Identifier: BSD-2-Clause */
/* URLs (docs/lld/urls.md). */
#ifndef TQ_URL_H
#define TQ_URL_H

#include <CoreFoundation/CFURL.h>
#include <sys/stat.h>

#include "TqInternal.h"

typedef struct {
    long start, length; /* start is -1 if there is none */
} TqPart;

typedef struct {
    TqPart scheme, authority, user, password, host, port, path, query, fragment;
    bool opaque;
    bool brackets; /* around the host, which does not include them */
} TqURLParts;

/* ---- Text. What is returned is zero-terminated and from malloc. */

void TqURLSplit(const char *text, long length, TqURLParts *parts);
/* The repairs of §3. NULL if it is no URL. */
typedef enum { TqURLStrict, TqURLWithBrackets, TqURLRepaired } TqURLRule;
char *TqURLCheck(const char *text, long length, TqURLRule rule);
char *TqURLResolve(const char *text, const TqURLParts *parts, const char *base, const TqURLParts *base_parts, bool drops_parents);
/* The text with its path without points. */
char *TqURLStandardize(const char *text, const TqURLParts *parts);
/* The part with no escapes, or NULL if that is not text. */
CFStringRef TqURLDecode(const char *text, TqPart part);
/* What may not stand in a path as %XX. */
TQ_SHARED char *TqURLEscapePath(const char *path);
/* The text with another path. */
char *TqURLWithPath(const char *text, const TqURLParts *parts, const char *path, long length);
char *TqConcat(int count, ...); /* of char * and long pairs */

/* ---- Objects */

typedef struct TqURL {
    char *text;
    long length;
    TqURLParts parts;
    CFStringRef string;
    CFURLRef base; /* absolute */
    CFMutableDictionaryRef values; /* what the program set; under the lock of TqURLValues.m */
} TqURL;

/* The text is taken, and freed with the URL or, if it is NULL, there is no URL. The caller releases the result. */
CFURLRef TqURLCreate(void *class, char *text, CFURLRef base);
const TqURL *TqURLOf(CFURLRef url);
TqURL *TqURLMakeBody(char *text, CFURLRef base);
void TqURLEndBody(TqURL *url);
/* One that has no base. The caller releases it. */
CFURLRef TqURLCopyAbsolute(CFURLRef url);

typedef enum { TqIsNoFolder, TqIsFolder, TqAskTheDisk } TqFolderness;
/* The text and base of a file's URL. base may be NULL, and then a relative path has the working folder. */
char *TqURLTextOfPath(CFStringRef path, TqFolderness folder, CFURLRef *base);
char *TqURLTextOfBytes(const char *path, TqFolderness folder, CFURLRef *base);
bool TqURLIsFile(CFURLRef url);
/* The path of a file's URL for the system. */
bool TqURLGetPath(CFURLRef url, char path[], size_t size);
char *TqURLTextAppending(const TqURL *url, CFStringRef part, TqFolderness folder);
char *TqURLTextWithoutLast(const TqURL *url);
char *TqURLTextWithExtension(const TqURL *url, CFStringRef extension);
char *TqURLTextWithoutExtension(const TqURL *url);

bool TqURLCopyValue(CFURLRef url, CFStringRef key, CFTypeRef *value, CFErrorRef *error);
bool TqURLSetValue(CFURLRef url, CFStringRef key, CFTypeRef value, CFErrorRef *error);
void TqURLRemember(CFURLRef url, CFStringRef key, CFTypeRef value);
void TqURLForget(CFURLRef url, CFStringRef key);

/* ---- Files (TqFileErrors.m) */

/* An error of Cocoa's domain for one of the system's. The caller releases it. */
TQ_SHARED CFErrorRef TqFileErrorCreate(int error, bool writing, CFStringRef path, CFURLRef url);
TQ_SHARED CFErrorRef TqCocoaErrorCreate(CFIndex code, CFStringRef path, CFURLRef url);

#endif
