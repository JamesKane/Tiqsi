/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/locale-seam.md §11 */
#include "TqPattern.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct TqPattern {
    _Atomic int users;
    TqRegex *regex; /* never run itself, so any thread may clone it */
};

/* The characters of any string. Free them. */
static UniChar *units_of(CFStringRef text, CFIndex *length) {
    *length = CFStringGetLength(text);
    UniChar *units = malloc((size_t)*length * 2 + 2);
    CFStringGetCharacters(text, CFRangeMake(0, *length), units);
    units[*length] = 0;
    return units;
}

TqPattern *TqPatternCreate(CFStringRef text, unsigned options, const char **error) {
    CFIndex length;
    UniChar *units = units_of(text, &length);
    TqRegex *regex = TqRegexOpen(units, length, options, error);
    free(units);
    if (!regex)
        return NULL;
    TqPattern *made = calloc(1, sizeof *made);
    atomic_init(&made->users, 1);
    made->regex = regex;
    return made;
}
void TqPatternRelease(TqPattern *pattern) {
    if (pattern && atomic_fetch_sub(&pattern->users, 1) == 1) {
        TqRegexClose(pattern->regex);
        free(pattern);
    }
}

TqPattern *TqPatternCopyCached(CFStringRef text, unsigned options, const char **error) {
    enum { Kept = 8 };
    static struct { CFStringRef text; unsigned options; TqPattern *pattern; } kept[Kept];
    static unsigned next;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    text = CFStringCreateCopy(NULL, text); /* one of ours, so that comparing it calls no program */
    TqPattern *found = NULL;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < Kept && !found; i++)
        if (kept[i].pattern && kept[i].options == options && CFEqual(kept[i].text, text))
            atomic_fetch_add(&(found = kept[i].pattern)->users, 1);
    pthread_mutex_unlock(&lock);
    if (found || !(found = TqPatternCreate(text, options, error))) {
        CFRelease(text);
        return found;
    }
    atomic_fetch_add(&found->users, 1);
    pthread_mutex_lock(&lock);
    unsigned place = next++ % Kept;
    CFStringRef old_text = kept[place].text;
    TqPattern *old = kept[place].pattern;
    kept[place].text = text;
    kept[place].options = options;
    kept[place].pattern = found;
    pthread_mutex_unlock(&lock);
    if (old)
        CFRelease(old_text);
    TqPatternRelease(old);
    return found;
}

int TqPatternGroups(const TqPattern *pattern) { return TqRegexGroups(pattern->regex); }
int TqPatternGroupNamed(const TqPattern *pattern, const char *name) { return TqRegexGroupNamed(pattern->regex, name); }

static bool call(const CFRange *ranges, int count, unsigned flags, void *info) {
    return ((bool (^)(const CFRange *, int, unsigned))info)(ranges, count, flags);
}
typedef struct {
    UniChar *units;
    TqRegex *regex;
} Run;
static void end_run(Run *run) { /* also if an exception leaves the block */
    TqRegexClose(run->regex);
    free(run->units);
}
void TqPatternRun(TqPattern *pattern, CFStringRef text, CFRange range, unsigned options, bool (^take)(const CFRange *, int, unsigned)) {
    CFIndex length;
    Run run __attribute__((cleanup(end_run))) = {0};
    run.units = units_of(text, &length);
    run.regex = TqRegexClone(pattern->regex);
    if (run.regex)
        TqRegexRun(run.regex, run.units, length, range, options, call, (void *)take);
}
CFRange TqPatternFind(TqPattern *pattern, CFStringRef text, CFRange range, unsigned options) {
    __block CFRange found = CFRangeMake(kCFNotFound, 0);
    TqPatternRun(pattern, text, range, options, ^bool(const CFRange *ranges, int count, unsigned flags) {
        (void)flags;
        if (count)
            found = ranges[0];
        return false;
    });
    return found;
}

CFStringRef TqPatternFill(CFStringRef template, CFStringRef text, const CFRange *ranges, int count) {
    CFMutableStringRef result = CFStringCreateMutable(NULL, 0);
    CFIndex length;
    UniChar *units = units_of(template, &length);
    CFIndex plain = 0, i = 0; /* what is from plain to i is copied as it is */
    while (i < length) {
        if (units[i] == '\\') {
            CFStringAppendCharacters(result, units + plain, i - plain);
            plain = i + 1; /* the character after it is plain, whatever it is */
            i += 2;
        } else if (units[i] == '$' && i + 1 < length && units[i + 1] >= '0' && units[i + 1] <= '9') {
            CFStringAppendCharacters(result, units + plain, i - plain);
            int number = units[++i] - '0';
            for (i++; i < length && units[i] >= '0' && units[i] <= '9' && number * 10 + units[i] - '0' < count; i++)
                number = number * 10 + units[i] - '0';
            if (number < count && ranges[number].location != kCFNotFound) {
                CFStringRef group = CFStringCreateWithSubstring(NULL, text, ranges[number]);
                CFStringAppend(result, group);
                CFRelease(group);
            }
            plain = i;
        } else
            i++;
    }
    if (plain < length)
        CFStringAppendCharacters(result, units + plain, length - plain);
    free(units);
    return result;
}

static TqPattern *for_string(CFStringRef pattern, CFOptionFlags options) {
    return TqPatternCopyCached(pattern, options & kCFCompareCaseInsensitive ? TqPatternIgnoresCase : 0, NULL);
}
CFRange TqStringFindPattern(CFStringRef text, CFStringRef pattern, CFRange range, CFOptionFlags options) {
    TqPattern *found = for_string(pattern, options);
    if (!found)
        return CFRangeMake(kCFNotFound, 0);
    CFRange result = TqPatternFind(found, text, range, options & kCFCompareAnchored ? TqMatchAnchored : 0);
    TqPatternRelease(found);
    return result;
}
CFIndex TqReplacePattern(CFMutableStringRef text, CFStringRef pattern, CFStringRef template, CFRange range, CFOptionFlags options) {
    TqPattern *found = for_string(pattern, options);
    if (!found)
        return 0;
    CFStringRef before = CFStringCreateCopy(NULL, text);
    __block CFIndex count = 0, moved = 0;
    TqPatternRun(found, before, range, options & kCFCompareAnchored ? TqMatchAnchored : 0, ^bool(const CFRange *ranges, int groups, unsigned flags) {
        (void)flags;
        if (!groups)
            return true;
        CFStringRef piece = TqPatternFill(template, before, ranges, groups);
        CFStringReplace(text, CFRangeMake(ranges[0].location + moved, ranges[0].length), piece);
        moved += CFStringGetLength(piece) - ranges[0].length;
        CFRelease(piece);
        count++;
        return true;
    });
    CFRelease(before);
    TqPatternRelease(found);
    return count;
}
