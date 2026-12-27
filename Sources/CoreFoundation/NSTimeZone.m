/* SPDX-License-Identifier: BSD-2-Clause */
/* NSTimeZone and CFTimeZone (docs/lld/calendars.md §1). */
#include <CoreFoundation/CFTimeZone.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSString.h>
#import <Foundation/NSTimeZone.h>

#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include "TqLocale.h"
#include "TqRuntime.h"
#include "TqUncounted.h"
#include "TqZone.h"

const CFNotificationName kCFTimeZoneSystemTimeZoneDidChangeNotification = CFSTR("kCFTimeZoneSystemTimeZoneDidChangeNotification");
NSNotificationName const NSSystemTimeZoneDidChangeNotification = @"kCFTimeZoneSystemTimeZoneDidChangeNotification";

#define ZONES "/usr/share/zoneinfo/"
enum { LongestName = 80, MostSeconds = 18 * 3600, LargestFile = 1 << 20 };

typedef struct {
    TqInstance base;
    CFStringRef name;
    CFDataRef data;
    TqZoneRules *rules; /* NULL: always the offset */
    int32_t offset;
    char ascii[LongestName];
} TqTimeZone;

@interface TqConcreteTimeZone : NSTimeZone
@end
@interface TqLocalTimeZone : NSTimeZone
@end
@interface TqTimeZonePlaceholder : NSTimeZone
@end
TQ_DECLARE_CLASS(TqConcreteTimeZone);
TQ_DECLARE_CLASS(TqLocalTimeZone);
TQ_DECLARE_CLASS(TqTimeZonePlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqTimeZonePlaceholder), TqTypeTimeZone};
static const TqInstance local = {TQ_CLASS_ADDRESS(TqLocalTimeZone), TqTypeTimeZone};

/* ---- Making one */

static TqTimeZone *make(CFAllocatorRef allocator, const char *name) {
    TqTimeZone *zone = TqCreate(allocator, TQ_CLASS_ADDRESS(TqConcreteTimeZone), TqTypeTimeZone, sizeof *zone);
    if (!zone)
        TqFail("no memory for a time zone");
    TqCopyText(zone->ascii, name, sizeof zone->ascii);
    zone->name = CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
    return zone;
}

/* The name is rounded to the minute, and the offset is not. */
static TqTimeZone *create_fixed(CFAllocatorRef allocator, double seconds) {
    if (!(fabs(seconds) <= MostSeconds))
        return NULL;
    int offset = (int)seconds, minutes = (abs(offset) + 30) / 60;
    char name[LongestName] = "GMT";
    if (minutes)
        snprintf(name, sizeof name, "GMT%c%02d%02d", offset < 0 ? '-' : '+', minutes / 60, minutes % 60);
    TqTimeZone *zone = make(allocator, name);
    zone->offset = offset;
    zone->data = CFDataCreate(NULL, NULL, 0);
    return zone;
}

/* GMT, or UTC, and then +h, +hh, +hhmm or +hh:mm. */
static bool parse_fixed(const char *name, int *seconds) {
    if (strncmp(name, "GMT", 3) && strncmp(name, "UTC", 3))
        return false;
    name += 3;
    *seconds = 0;
    if (!*name)
        return true;
    if (*name != '+' && *name != '-')
        return false;
    bool west = *name++ == '-';
    size_t digits = strspn(name, "0123456789");
    int value[4] = {0};
    for (size_t i = 0; i < digits && i < 4; i++)
        value[i] = name[i] - '0';
    int hours, minutes = 0;
    const char *rest = name + digits;
    if (digits == 4 && !*rest) {
        hours = value[0] * 10 + value[1];
        minutes = value[2] * 10 + value[3];
    } else if (digits == 1 || digits == 2) {
        hours = digits == 1 ? value[0] : value[0] * 10 + value[1];
        if (*rest == ':' && strspn(rest + 1, "0123456789") == 2 && !rest[3])
            minutes = (rest[1] - '0') * 10 + rest[2] - '0';
        else if (*rest)
            return false;
    } else {
        return false;
    }
    if (minutes > 59 || hours * 60 + minutes > MostSeconds / 60)
        return false;
    *seconds = (hours * 60 + minutes) * 60 * (west ? -1 : 1);
    return true;
}

/* The names of three letters that ICU knows. */
static const char *place_of(const char *name) {
    static const char *const places[][2] = {
        {"ACT", "Australia/Darwin"}, {"AET", "Australia/Sydney"}, {"AGT", "America/Argentina/Buenos_Aires"}, {"ART", "Africa/Cairo"},
        {"AST", "America/Anchorage"}, {"BET", "America/Sao_Paulo"}, {"BST", "Asia/Dhaka"}, {"CAT", "Africa/Harare"},
        {"CNT", "America/St_Johns"}, {"CST", "America/Chicago"}, {"CTT", "Asia/Shanghai"}, {"EAT", "Africa/Addis_Ababa"},
        {"ECT", "Europe/Paris"}, {"IET", "America/Indiana/Indianapolis"}, {"IST", "Asia/Kolkata"}, {"JST", "Asia/Tokyo"},
        {"MIT", "Pacific/Apia"}, {"NET", "Asia/Yerevan"}, {"NST", "Pacific/Auckland"}, {"PLT", "Asia/Karachi"},
        {"PNT", "America/Phoenix"}, {"PRT", "America/Puerto_Rico"}, {"PST", "America/Los_Angeles"}, {"SST", "Pacific/Guadalcanal"},
        {"VST", "Asia/Ho_Chi_Minh"}};
    for (size_t i = 0; i < sizeof places / sizeof *places; i++)
        if (!strcmp(places[i][0], name))
            return places[i][1];
    return name;
}

/* Letters, digits, _ + - and single slashes: nothing that leaves the folder. */
static bool is_safe(const char *name) {
    if (!*name || strlen(name) >= LongestName)
        return false;
    for (const char *c = name; *c; c++) {
        bool plain = (*c >= '0' && *c <= '9') || (*c >= 'A' && *c <= 'Z') || (*c >= 'a' && *c <= 'z') || *c == '_' || *c == '+' || *c == '-';
        if (!plain && (*c != '/' || c == name || c[1] == '/' || !c[1]))
            return false;
    }
    return true;
}

/* Whether each part is in its folder in just this case: a Mac's file system finds others too. */
static bool is_exact(const char *name) {
    char path[PATH_MAX] = ZONES;
    while (*name) {
        size_t length = strcspn(name, "/");
        DIR *folder = opendir(path);
        bool found = false;
        for (struct dirent *entry; folder && !found && (entry = readdir(folder)); )
            found = strlen(entry->d_name) == length && !memcmp(entry->d_name, name, length);
        if (folder)
            closedir(folder);
        if (!found)
            return false;
        size_t end = strlen(path);
        memcpy(path + end, name, length);
        path[end + length] = '/';
        path[end + length + 1] = 0;
        name += length + (name[length] == '/');
    }
    return true;
}

static CFDataRef copy_file(const char *name) {
    char path[PATH_MAX];
    snprintf(path, sizeof path, ZONES "%s", name);
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0)
        return NULL;
    struct stat about;
    CFMutableDataRef data = NULL;
    if (!fstat(file, &about) && S_ISREG(about.st_mode) && about.st_size > 0 && about.st_size <= LargestFile) {
        data = CFDataCreateMutable(NULL, 0);
        CFDataSetLength(data, about.st_size);
        if (read(file, CFDataGetMutableBytePtr(data), (size_t)about.st_size) != about.st_size) {
            CFRelease(data);
            data = NULL;
        }
    }
    close(file);
    return data;
}

static TqTimeZone *create_named(CFAllocatorRef allocator, const char *name);
static TqTimeZone *create_offset(CFAllocatorRef allocator, double seconds) {
    return seconds == 0 ? create_named(allocator, "GMT") : create_fixed(allocator, seconds);
}

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER; /* of the table and the three below */
static CFMutableDictionaryRef table;                     /* the zones with a file; they stay */
static TqTimeZone *system_zone;
static CFTimeZoneRef chosen_zone;
static CFDictionaryRef abbreviations;

static TqTimeZone *create_named(CFAllocatorRef allocator, const char *name) {
    int seconds;
    if (!strcmp(name, "UTC"))
        name = "GMT";
    if (!is_safe(name) && !strchr(name, ':'))
        return NULL;
    CFStringRef key = CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
    pthread_mutex_lock(&lock);
    if (!table)
        table = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    TqTimeZone *zone = (TqTimeZone *)CFDictionaryGetValue(table, key);
    if (zone)
        CFRetain(zone);
    pthread_mutex_unlock(&lock);
    const char *place = place_of(name);
    if (!zone && is_safe(place) && is_exact(place)) {
        CFDataRef data = copy_file(place);
        TqZoneRules *rules = data ? TqZoneParse(CFDataGetBytePtr(data), (size_t)CFDataGetLength(data)) : NULL;
        if (rules) {
            zone = make(NULL, name);
            zone->rules = rules;
            zone->data = CFRetain(data);
            pthread_mutex_lock(&lock);
            TqTimeZone *other = (TqTimeZone *)CFDictionaryGetValue(table, key);
            if (other) { /* made meanwhile */
                CFRelease(zone);
                zone = (TqTimeZone *)CFRetain(other);
            } else {
                CFDictionarySetValue(table, key, zone);
            }
            pthread_mutex_unlock(&lock);
        }
        if (data)
            CFRelease(data);
    }
    CFRelease(key);
    return zone ? zone : parse_fixed(name, &seconds) ? create_fixed(allocator, seconds) : NULL;
}

static TqTimeZone *create_from(CFAllocatorRef allocator, CFStringRef name) {
    char text[LongestName];
    return name && CFStringGetCString(name, text, sizeof text, kCFStringEncodingASCII) ? create_named(allocator, text) : NULL;
}

/* ---- The system's */

static bool read_line(const char *path, char *text, size_t size) {
    int file = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t length = file < 0 ? -1 : read(file, text, size - 1);
    if (file >= 0)
        close(file);
    if (length <= 0)
        return false;
    text[length] = 0;
    text[strcspn(text, " \t\r\n")] = 0;
    return *text;
}

static TqTimeZone *create_system(void) {
    const char *asked = getenv("TZ");
    TqTimeZone *zone = asked && *asked ? create_named(NULL, asked) : NULL;
    char target[PATH_MAX];
    if (!zone) {
        ssize_t length = readlink("/etc/localtime", target, sizeof target - 1);
        target[length > 0 ? length : 0] = 0;
        const char *name = strstr(target, "zoneinfo/");
        zone = name ? create_named(NULL, name + strlen("zoneinfo/")) : NULL;
    }
    if (!zone && (read_line("/var/db/zoneinfo", target, sizeof target) || read_line("/etc/timezone", target, sizeof target)))
        zone = create_named(NULL, target);
    return zone ? zone : create_fixed(NULL, 0);
}

CFTimeZoneRef CFTimeZoneCopySystem(void) {
    pthread_mutex_lock(&lock);
    TqTimeZone *zone = system_zone ? (TqTimeZone *)CFRetain(system_zone) : NULL;
    pthread_mutex_unlock(&lock);
    if (zone)
        return (CFTimeZoneRef)(void *)zone;
    zone = create_system();
    pthread_mutex_lock(&lock);
    if (system_zone) {
        CFRelease(zone);
        zone = system_zone;
    } else {
        system_zone = zone;
    }
    CFRetain(zone);
    pthread_mutex_unlock(&lock);
    return (CFTimeZoneRef)(void *)zone;
}

void CFTimeZoneResetSystem(void) {
    pthread_mutex_lock(&lock);
    TqTimeZone *before = system_zone;
    system_zone = NULL;
    pthread_mutex_unlock(&lock);
    if (!before)
        return;
    CFTimeZoneRef now = CFTimeZoneCopySystem();
    if (!CFEqual(now, before))
        CFNotificationCenterPostNotification(CFNotificationCenterGetLocalCenter(), kCFTimeZoneSystemTimeZoneDidChangeNotification, NULL, NULL, true);
    CFRelease(now);
    CFRelease(before);
}

CFTimeZoneRef CFTimeZoneCopyDefault(void) {
    pthread_mutex_lock(&lock);
    CFTimeZoneRef zone = chosen_zone ? CFRetain(chosen_zone) : NULL;
    pthread_mutex_unlock(&lock);
    return zone ? zone : CFTimeZoneCopySystem();
}

void CFTimeZoneSetDefault(CFTimeZoneRef zone) {
    if (zone)
        CFRetain(zone);
    pthread_mutex_lock(&lock);
    CFTimeZoneRef before = chosen_zone;
    chosen_zone = zone;
    pthread_mutex_unlock(&lock);
    if (before)
        CFRelease(before);
}

/* ---- Abbreviations */

CFDictionaryRef CFTimeZoneCopyAbbreviationDictionary(void) {
    pthread_mutex_lock(&lock);
    if (!abbreviations)
        abbreviations = (CFDictionaryRef)[@{
            @"ADT": @"America/Halifax", @"AKDT": @"America/Juneau", @"AKST": @"America/Juneau", @"ART": @"America/Argentina/Buenos_Aires",
            @"AST": @"America/Halifax", @"BDT": @"Asia/Dhaka", @"BRST": @"America/Sao_Paulo", @"BRT": @"America/Sao_Paulo",
            @"BST": @"Europe/London", @"CAT": @"Africa/Harare", @"CDT": @"America/Chicago", @"CEST": @"Europe/Paris",
            @"CET": @"Europe/Paris", @"CLST": @"America/Santiago", @"CLT": @"America/Santiago", @"COT": @"America/Bogota",
            @"CST": @"America/Chicago", @"EAT": @"Africa/Addis_Ababa", @"EDT": @"America/New_York", @"EEST": @"Europe/Athens",
            @"EET": @"Europe/Athens", @"EST": @"America/New_York", @"GMT": @"GMT", @"GST": @"Asia/Dubai", @"HKT": @"Asia/Hong_Kong",
            @"HST": @"Pacific/Honolulu", @"ICT": @"Asia/Bangkok", @"IRST": @"Asia/Tehran", @"IST": @"Asia/Kolkata", @"JST": @"Asia/Tokyo",
            @"KST": @"Asia/Seoul", @"MDT": @"America/Denver", @"MSD": @"Europe/Moscow", @"MSK": @"Europe/Moscow", @"MST": @"America/Phoenix",
            @"NDT": @"America/St_Johns", @"NST": @"America/St_Johns", @"NZDT": @"Pacific/Auckland", @"NZST": @"Pacific/Auckland",
            @"PDT": @"America/Los_Angeles", @"PET": @"America/Lima", @"PHT": @"Asia/Manila", @"PKT": @"Asia/Karachi",
            @"PST": @"America/Los_Angeles", @"SGT": @"Asia/Singapore", @"TRT": @"Europe/Istanbul", @"UTC": @"UTC", @"WAT": @"Africa/Lagos",
            @"WEST": @"Europe/Lisbon", @"WET": @"Europe/Lisbon", @"WIT": @"Asia/Jakarta"} retain];
    CFDictionaryRef result = CFRetain(abbreviations);
    pthread_mutex_unlock(&lock);
    return result;
}

void CFTimeZoneSetAbbreviationDictionary(CFDictionaryRef dictionary) {
    if (!dictionary)
        return;
    CFDictionaryRef copy = CFDictionaryCreateCopy(NULL, dictionary);
    pthread_mutex_lock(&lock);
    CFDictionaryRef before = abbreviations;
    abbreviations = copy;
    pthread_mutex_unlock(&lock);
    if (before)
        CFRelease(before);
}

static TqTimeZone *create_abbreviated(CFAllocatorRef allocator, CFStringRef abbreviation) {
    char text[LongestName];
    int seconds;
    if (!abbreviation)
        return NULL;
    CFDictionaryRef known = CFTimeZoneCopyAbbreviationDictionary();
    CFStringRef name = CFDictionaryGetValue(known, abbreviation);
    TqTimeZone *zone = name ? create_from(allocator, name) : NULL;
    CFRelease(known);
    if (!zone && CFStringGetCString(abbreviation, text, sizeof text, kCFStringEncodingASCII) && parse_fixed(text, &seconds))
        zone = create_fixed(allocator, seconds);
    return zone;
}

/* ---- Answers. A zone of a program's own class is asked by its methods. */

static TqTimeZone *known(CFTimeZoneRef zone) { return TQ_IS(zone, TqConcreteTimeZone) ? (TqTimeZone *)(void *)(uintptr_t)zone : NULL; }
static NSDate *date(CFAbsoluteTime time) { return [NSDate dateWithTimeIntervalSinceReferenceDate:time]; }
static int64_t unix_time(CFAbsoluteTime time) {
    double seconds = floor(time + kCFAbsoluteTimeIntervalSince1970);
    return seconds >= 0x1p62 ? INT64_MAX : seconds <= -0x1p62 || isnan(seconds) ? INT64_MIN : (int64_t)seconds;
}
static TqZoneMoment moment(const TqTimeZone *zone, CFAbsoluteTime time) {
    return zone->rules ? TqZoneAt(zone->rules, unix_time(time)) : (TqZoneMoment){zone->offset, 0, false};
}

CFTypeID CFTimeZoneGetTypeID(void) { return TqTypeTimeZone; }
CFStringRef CFTimeZoneGetName(CFTimeZoneRef zone) { return known(zone) ? known(zone)->name : (CFStringRef)[(NSTimeZone *)zone name]; }
CFDataRef CFTimeZoneGetData(CFTimeZoneRef zone) { return known(zone) ? known(zone)->data : (CFDataRef)[(NSTimeZone *)zone data]; }
CFTimeInterval CFTimeZoneGetSecondsFromGMT(CFTimeZoneRef zone, CFAbsoluteTime time) {
    return known(zone) ? moment(known(zone), time).offset : (CFTimeInterval)[(NSTimeZone *)zone secondsFromGMTForDate:date(time)];
}
Boolean CFTimeZoneIsDaylightSavingTime(CFTimeZoneRef zone, CFAbsoluteTime time) {
    return known(zone) ? moment(known(zone), time).daylight : [(NSTimeZone *)zone isDaylightSavingTimeForDate:date(time)];
}
CFTimeInterval CFTimeZoneGetDaylightSavingTimeOffset(CFTimeZoneRef zone, CFAbsoluteTime time) {
    return known(zone) ? moment(known(zone), time).saving : [(NSTimeZone *)zone daylightSavingTimeOffsetForDate:date(time)];
}
CFAbsoluteTime CFTimeZoneGetNextDaylightSavingTimeTransition(CFTimeZoneRef zone, CFAbsoluteTime time) {
    int64_t next;
    if (!known(zone))
        return [[(NSTimeZone *)zone nextDaylightSavingTimeTransitionAfterDate:date(time)] timeIntervalSinceReferenceDate];
    return known(zone)->rules && TqZoneNext(known(zone)->rules, unix_time(time), &next) ? (double)next - kCFAbsoluteTimeIntervalSince1970 : 0;
}

static CFStringRef copy_name(const TqTimeZone *zone, TqZoneName style, TqLocale *locale, CFAbsoluteTime time) {
    char name[LongestName];
    TqCopyText(name, place_of(zone->ascii), sizeof name);
    if (!zone->rules && strlen(name) == 8) /* GMT+0130, which ICU writes with a colon */
        snprintf(name, sizeof name, "%.6s:%s", zone->ascii, zone->ascii + 6);
    return TqDataCopyZoneName(TqLocaleName(locale), name, style, time);
}
CFStringRef CFTimeZoneCopyAbbreviation(CFTimeZoneRef zone, CFAbsoluteTime time) {
    if (known(zone))
        return copy_name(known(zone), moment(known(zone), time).daylight ? TqZoneShortDaylight : TqZoneShortStandard, TqLocaleCurrent(), time);
    return (CFStringRef)[[(NSTimeZone *)zone abbreviationForDate:date(time)] copy];
}
CFStringRef CFTimeZoneCopyLocalizedName(CFTimeZoneRef zone, CFTimeZoneNameStyle style, CFLocaleRef locale) {
    if (style < kCFTimeZoneNameStyleStandard || style > kCFTimeZoneNameStyleShortGeneric)
        return NULL;
    TqLocale *in = locale ? TqLocaleOf(locale) : TqLocaleNamed(CFSTR(""));
    if (known(zone) && in)
        return copy_name(known(zone), (TqZoneName)style, in, CFAbsoluteTimeGetCurrent());
    return (CFStringRef)[[(NSTimeZone *)zone localizedName:(NSTimeZoneNameStyle)style locale:(NSLocale *)locale] copy];
}

static CFComparisonResult compare_names(const void *a, const void *b, void *context) {
    (void)context;
    return CFStringCompare(a, b, 0);
}
CFArrayRef CFTimeZoneCopyKnownNames(void) {
    CFArrayRef places = TqDataCopyList(TqListZones);
    CFMutableArrayRef names = CFArrayCreateMutableCopy(NULL, 0, places);
    CFRelease(places);
    if (!CFArrayContainsValue(names, CFRangeMake(0, CFArrayGetCount(names)), CFSTR("GMT")))
        CFArrayAppendValue(names, CFSTR("GMT"));
    CFArraySortValues(names, CFRangeMake(0, CFArrayGetCount(names)), compare_names, NULL);
    return names;
}

CFTimeZoneRef CFTimeZoneCreate(CFAllocatorRef allocator, CFStringRef name, CFDataRef data) {
    (void)data; /* the name decides, as on a Mac */
    return (CFTimeZoneRef)(void *)create_from(allocator, name);
}
CFTimeZoneRef CFTimeZoneCreateWithTimeIntervalFromGMT(CFAllocatorRef allocator, CFTimeInterval seconds) {
    return (CFTimeZoneRef)(void *)create_offset(allocator, seconds);
}
CFTimeZoneRef CFTimeZoneCreateWithName(CFAllocatorRef allocator, CFStringRef name, Boolean abbreviated) {
    TqTimeZone *zone = abbreviated ? create_abbreviated(allocator, name) : NULL;
    return (CFTimeZoneRef)(void *)(zone ? zone : create_from(allocator, name));
}

/* ---- NSTimeZone */

#define ABSTRACT()                                                                                  \
    TqRaise(TqInvalidArgument, "*** -[%s %s]: method only defined for abstract class.  Define -[%s %s]!", object_getClassName(self),        \
            sel_getName(_cmd), object_getClassName(self), sel_getName(_cmd))

@implementation NSTimeZone
+ (instancetype)allocWithZone:(NSZone *)zone { return self == [NSTimeZone class] ? (id)&placeholder : [super allocWithZone:zone]; }
- (CFTypeID)tq_typeID { return TqTypeTimeZone; }
- (NSString *)name { ABSTRACT(); }
- (NSData *)data { ABSTRACT(); }
- (NSInteger)secondsFromGMTForDate:(NSDate *)when { (void)when; ABSTRACT(); }
- (NSString *)abbreviationForDate:(NSDate *)when { (void)when; ABSTRACT(); }
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)when { (void)when; ABSTRACT(); }
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)when { return [self isDaylightSavingTimeForDate:when] ? 3600 : 0; }
- (NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)when { (void)when; return nil; }
- (id)copyWithZone:(NSZone *)zone { (void)zone; return [self retain]; }
- (BOOL)isEqual:(id)object { return self == object || ([object isKindOfClass:[NSTimeZone class]] && [self isEqualToTimeZone:object]); }
- (NSUInteger)hash { return [[self name] hash]; }
@end

@implementation NSTimeZone (NSExtendedTimeZone)
+ (NSTimeZone *)systemTimeZone { return [(NSTimeZone *)CFTimeZoneCopySystem() autorelease]; }
+ (void)resetSystemTimeZone { CFTimeZoneResetSystem(); }
+ (NSTimeZone *)defaultTimeZone { return [(NSTimeZone *)CFTimeZoneCopyDefault() autorelease]; }
+ (void)setDefaultTimeZone:(NSTimeZone *)zone { CFTimeZoneSetDefault((CFTimeZoneRef)zone); }
+ (NSTimeZone *)localTimeZone { return (id)&local; }
+ (NSArray *)knownTimeZoneNames { return [(NSArray *)CFTimeZoneCopyKnownNames() autorelease]; }
+ (NSDictionary *)abbreviationDictionary { return [(NSDictionary *)CFTimeZoneCopyAbbreviationDictionary() autorelease]; }
+ (void)setAbbreviationDictionary:(NSDictionary *)dictionary { CFTimeZoneSetAbbreviationDictionary((CFDictionaryRef)dictionary); }
+ (NSString *)timeZoneDataVersion { return [(NSString *)TqDataCopyVersionOfZones() autorelease]; }
- (NSInteger)secondsFromGMT { return [self secondsFromGMTForDate:[NSDate date]]; }
- (NSString *)abbreviation { return [self abbreviationForDate:[NSDate date]]; }
- (BOOL)isDaylightSavingTime { return [self isDaylightSavingTimeForDate:[NSDate date]]; }
- (NSTimeInterval)daylightSavingTimeOffset { return [self daylightSavingTimeOffsetForDate:[NSDate date]]; }
- (NSDate *)nextDaylightSavingTimeTransition { return [self nextDaylightSavingTimeTransitionAfterDate:[NSDate date]]; }
- (BOOL)isEqualToTimeZone:(NSTimeZone *)zone { return self == zone || [[self name] isEqual:[zone name]]; }
- (NSString *)description {
    return [NSString stringWithFormat:@"%@ (%@) offset %ld%s", [self name], [self abbreviation], (long)[self secondsFromGMT],
            [self isDaylightSavingTime] ? " (Daylight)" : ""];
}
- (NSString *)localizedName:(NSTimeZoneNameStyle)style locale:(NSLocale *)locale {
    CFTimeZoneRef zone = (CFTimeZoneRef)[NSTimeZone timeZoneWithName:[self name]];
    return zone ? [(NSString *)CFTimeZoneCopyLocalizedName(zone, (CFTimeZoneNameStyle)style, (CFLocaleRef)locale) autorelease] : nil;
}
@end

@implementation NSTimeZone (NSTimeZoneCreation)
+ (instancetype)timeZoneWithName:(NSString *)name { return [[[self alloc] initWithName:name] autorelease]; }
+ (instancetype)timeZoneWithName:(NSString *)name data:(NSData *)data { return [[[self alloc] initWithName:name data:data] autorelease]; }
+ (instancetype)timeZoneForSecondsFromGMT:(NSInteger)seconds { return [(id)create_offset(NULL, seconds) autorelease]; }
+ (instancetype)timeZoneWithAbbreviation:(NSString *)abbreviation { return [(id)create_abbreviated(NULL, (CFStringRef)abbreviation) autorelease]; }
- (instancetype)initWithName:(NSString *)name { return [self initWithName:name data:nil]; }
- (instancetype)initWithName:(NSString *)name data:(NSData *)data { /* of a program's subclass */
    (void)name, (void)data;
    return [super init];
}
@end

#define SELF ((CFTimeZoneRef)self)
#define TIME [when timeIntervalSinceReferenceDate]
static NSDate *next_change(CFTimeZoneRef zone, CFAbsoluteTime time) {
    CFAbsoluteTime next = CFTimeZoneGetNextDaylightSavingTimeTransition(zone, time);
    return next != 0 ? date(next) : nil;
}

@implementation TqConcreteTimeZone
- (NSString *)name { return (NSString *)CFTimeZoneGetName(SELF); }
- (NSData *)data { return (NSData *)CFTimeZoneGetData(SELF); }
- (NSInteger)secondsFromGMTForDate:(NSDate *)when { return (NSInteger)CFTimeZoneGetSecondsFromGMT(SELF, TIME); }
- (NSString *)abbreviationForDate:(NSDate *)when { return [(NSString *)CFTimeZoneCopyAbbreviation(SELF, TIME) autorelease]; }
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)when { return CFTimeZoneIsDaylightSavingTime(SELF, TIME); }
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)when { return CFTimeZoneGetDaylightSavingTimeOffset(SELF, TIME); }
- (NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)when { return next_change(SELF, TIME); }
- (NSString *)localizedName:(NSTimeZoneNameStyle)style locale:(NSLocale *)locale {
    return [(NSString *)CFTimeZoneCopyLocalizedName(SELF, (CFTimeZoneNameStyle)style, (CFLocaleRef)locale) autorelease];
}
- (void)dealloc {
    TqTimeZone *zone = (TqTimeZone *)self;
    CFRelease(zone->name);
    if (zone->data)
        CFRelease(zone->data);
    TqZoneRulesEnd(zone->rules);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

#define SYSTEM [NSTimeZone systemTimeZone]
@implementation TqLocalTimeZone
- (NSString *)name { return [SYSTEM name]; }
- (NSData *)data { return [SYSTEM data]; }
- (NSInteger)secondsFromGMTForDate:(NSDate *)when { return [SYSTEM secondsFromGMTForDate:when]; }
- (NSString *)abbreviationForDate:(NSDate *)when { return [SYSTEM abbreviationForDate:when]; }
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)when { return [SYSTEM isDaylightSavingTimeForDate:when]; }
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)when { return [SYSTEM daylightSavingTimeOffsetForDate:when]; }
- (NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)when { return [SYSTEM nextDaylightSavingTimeTransitionAfterDate:when]; }
TQ_NEVER_COUNTED
@end

@implementation TqTimeZonePlaceholder
- (instancetype)initWithName:(NSString *)name data:(NSData *)data { (void)data; return (id)create_from(NULL, (CFStringRef)name); }
TQ_NEVER_COUNTED
@end
