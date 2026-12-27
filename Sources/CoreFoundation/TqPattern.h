/* SPDX-License-Identifier: BSD-2-Clause */
/* Regular expressions (docs/lld/locale-seam.md §11). Options are the bits of NSRegularExpression. */
#ifndef TQ_PATTERN_H
#define TQ_PATTERN_H

#include "TqInternal.h"

/* ---- The seam: Sources/Platform/TqICU.c. One is used by one thread at a time. */

typedef struct TqRegex TqRegex;
/* NULL, and the name of the error, which is static. */
TqRegex *TqRegexOpen(const UniChar *text, CFIndex length, unsigned options, const char **error);
TqRegex *TqRegexClone(const TqRegex *regex);
void TqRegexClose(TqRegex *regex);
int TqRegexGroups(const TqRegex *regex);
/* -1 if no group has the name. */
int TqRegexGroupNamed(const TqRegex *regex, const char *name);
/* Called with ranges, the whole match first and then each group, of which one that took no part begins at kCFNotFound; or with none, for
   progress and at the end. False ends the search. */
typedef bool (*TqRegexTake)(const CFRange *ranges, int count, unsigned flags, void *info);
void TqRegexRun(TqRegex *regex, const UniChar *text, CFIndex length, CFRange range, unsigned options, TqRegexTake take, void *info);

/* ---- Above it, for any thread */

typedef struct TqPattern TqPattern;
enum { TqPatternIgnoresCase = 1, TqPatternAllLines = 8, TqMatchCompletion = 2, TqMatchAnchored = 4 };
/* The caller releases it. NULL, and the name of the error. A cached one is found again by its text. */
TQ_SHARED TqPattern *TqPatternCreate(CFStringRef text, unsigned options, const char **error);
TQ_SHARED TqPattern *TqPatternCopyCached(CFStringRef text, unsigned options, const char **error);
TQ_SHARED void TqPatternRelease(TqPattern *pattern);
TQ_SHARED int TqPatternGroups(const TqPattern *pattern);
TQ_SHARED int TqPatternGroupNamed(const TqPattern *pattern, const char *name);
TQ_SHARED void TqPatternRun(TqPattern *pattern, CFStringRef text, CFRange range, unsigned options,
                            bool (^take)(const CFRange *ranges, int count, unsigned flags));
/* The first match, or kCFNotFound. */
TQ_SHARED CFRange TqPatternFind(TqPattern *pattern, CFStringRef text, CFRange range, unsigned options);
/* A template with the groups of a match in it. The caller releases it. */
TQ_SHARED CFStringRef TqPatternFill(CFStringRef template, CFStringRef text, const CFRange *ranges, int count);

/* What a string does with NSRegularExpressionSearch. */
CFRange TqStringFindPattern(CFStringRef text, CFStringRef pattern, CFRange range, CFOptionFlags options);
CFIndex TqReplacePattern(CFMutableStringRef text, CFStringRef pattern, CFStringRef template, CFRange range, CFOptionFlags options);

#endif
