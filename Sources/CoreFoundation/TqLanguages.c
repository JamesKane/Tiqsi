/* SPDX-License-Identifier: BSD-2-Clause */
/* Which of the languages that exist serve the person (docs/lld/bundles.md §3). */
#include <CoreFoundation/CFPreferences.h>
#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "TqBundle.h"

typedef struct {
    char language[9], script[5], region[4];
} Language;

/* Names from before there were codes, and codes that were replaced. */
static const char *const renamed[][2] = {
    {"English", "en"},  {"French", "fr"},     {"German", "de"}, {"Italian", "it"}, {"Dutch", "nl"},   {"Spanish", "es"},
    {"Swedish", "sv"},  {"Portuguese", "pt"}, {"Danish", "da"}, {"Finnish", "fi"}, {"Japanese", "ja"}, {"Korean", "ko"},
    {"Norwegian", "nb"}, {"no", "nb"},        {"iw", "he"},     {"in", "id"},      {"ji", "yi"},      {"tl", "fil"},
    {"mo", "ro"},
};
/* The region that a language, or a script of it, has if none is written. */
static const char *const assumed_regions[][3] = {
    {"en", "", "US"}, {"pt", "", "BR"}, {"es", "", "ES"}, {"fr", "", "FR"}, {"de", "", "DE"}, {"zh", "Hans", "CN"}, {"zh", "Hant", "TW"},
};
static bool is_one_of(const char *text, const char *list) { /* of regions of two letters, with a space after each */
    const char *found = *text ? strstr(list, text) : NULL;
    return found && strlen(text) == 2;
}

static bool parse(CFStringRef name, Language *result) {
    char text[64];
    *result = (Language){{0}, {0}, {0}};
    if (!CFStringGetCString(name, text, sizeof text, kCFStringEncodingASCII))
        return false;
    text[strcspn(text, "@.")] = 0;
    for (size_t i = 0; i < sizeof renamed / sizeof *renamed; i++)
        if (!strcasecmp(text, renamed[i][0]))
            strcpy(text, renamed[i][1]);
    char *rest = text, *part = strsep(&rest, "-_");
    if (strlen(part) < 2 || strlen(part) > 8)
        return false;
    for (int i = 0; part[i]; i++)
        result->language[i] = (char)tolower(part[i]);
    for (size_t i = 0; i < sizeof renamed / sizeof *renamed; i++)
        if (!strcmp(result->language, renamed[i][0]))
            strcpy(result->language, renamed[i][1]);
    while ((part = strsep(&rest, "-_"))) {
        size_t length = strlen(part);
        if (length == 4 && isalpha((unsigned char)*part) && !*result->region) {
            for (int i = 0; i < 4; i++)
                result->script[i] = (char)(i ? tolower(part[i]) : toupper(part[i]));
        } else if ((length == 2 || length == 3) && !*result->region) {
            for (size_t i = 0; i < length; i++)
                result->region[i] = (char)toupper(part[i]);
        }
    }
    if (!strcmp(result->language, "sh")) {
        strcpy(result->language, "sr");
        strcpy(result->script, "Latn");
    }
    if (!strcmp(result->language, "zh") && !*result->script)
        strcpy(result->script, is_one_of(result->region, "TW HK MO ") ? "Hant" : "Hans");
    if (!strcmp(result->language, "sr") && !strcmp(result->script, "Cyrl"))
        *result->script = 0; /* the usual one */
    return true;
}

static const char *assumed_region(const Language *language) {
    for (size_t i = 0; i < sizeof assumed_regions / sizeof *assumed_regions; i++)
        if (!strcmp(language->language, assumed_regions[i][0]) && !strcmp(language->script, assumed_regions[i][1]))
            return assumed_regions[i][2];
    return "";
}

/* The regions to ask for, the closest first; "" is a name without one. */
static int regions_for(const Language *wanted, const char *list[6]) {
    int count = 0;
    const char *region = wanted->region, *language = wanted->language;
    if (*region)
        list[count++] = region;
    if (!strcmp(language, "en") && *region && !is_one_of(region, "US CA PH PR GU AS UM VI MP MH ")) {
        list[count++] = "001";
        list[count++] = "GB";
    } else if (!strcmp(language, "es") && is_one_of(region, "AR BO CL CO CR CU DO EC GT HN MX NI PA PE PR PY SV US UY VE ")) {
        list[count++] = "419";
    } else if (!strcmp(language, "pt") && *region && strcmp(region, "BR")) {
        list[count++] = "PT";
    } else if (!strcmp(region, "MO")) {
        list[count++] = "HK";
    }
    list[count++] = "";
    return count;
}

static void add(CFMutableArrayRef result, CFStringRef name) {
    if (!CFArrayContainsValue(result, CFRangeMake(0, CFArrayGetCount(result)), name))
        CFArrayAppendValue(result, name);
}

/* The forms of one language. */
static void match(CFArrayRef existing, const Language *forms, const Language *wanted, CFMutableArrayRef result) {
    CFIndex count = CFArrayGetCount(existing);
    const char *regions[6];
    int levels = regions_for(wanted, regions);
    CFIndex close = CFArrayGetCount(result);
#define SAME(FORM) (!strcmp((FORM).language, wanted->language) && !strcmp((FORM).script, wanted->script))
    for (int level = 0; level <= levels; level++) {
        if (level == levels && *assumed_region(wanted) == 0)
            break;
        const char *region = level < levels ? regions[level] : assumed_region(wanted);
        if (level == levels && CFArrayGetCount(result) > close && strcmp(wanted->language, "zh"))
            break;
        for (CFIndex i = 0; i < count; i++)
            if (SAME(forms[i]) && !strcmp(forms[i].region, region))
                add(result, CFArrayGetValueAtIndex(existing, i));
    }
    for (CFIndex i = 0; i < count && CFArrayGetCount(result) == close; i++)
        if (SAME(forms[i]))
            add(result, CFArrayGetValueAtIndex(existing, i));
}

CFArrayRef TqLanguagesMatch(CFArrayRef existing, CFArrayRef preferred, CFStringRef assumed) {
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    CFIndex count = CFArrayGetCount(existing), wishes = CFArrayGetCount(preferred);
    Language *forms = calloc((size_t)count + 1, sizeof *forms), wanted;
    if (!forms)
        return result;
    for (CFIndex i = 0; i < count; i++)
        if (!parse(CFArrayGetValueAtIndex(existing, i), &forms[i]))
            *forms[i].language = 0;
    for (CFIndex i = 0; i < wishes && !CFArrayGetCount(result); i++)
        if (parse(CFArrayGetValueAtIndex(preferred, i), &wanted)) {
            match(existing, forms, &wanted, result);
            if (!CFArrayGetCount(result) && !strcmp(wanted.language, "nn")) { /* the two forms of Norwegian */
                strcpy(wanted.language, "nb");
                match(existing, forms, &wanted, result);
            }
        }
    if (!CFArrayGetCount(result) && assumed) {
        if (CFArrayContainsValue(existing, CFRangeMake(0, count), assumed))
            CFArrayAppendValue(result, assumed);
        else if (parse(assumed, &wanted))
            match(existing, forms, &wanted, result);
    }
    if (!CFArrayGetCount(result) && parse(CFSTR("en"), &wanted))
        match(existing, forms, &wanted, result);
    if (!CFArrayGetCount(result) && count)
        CFArrayAppendValue(result, CFArrayGetValueAtIndex(existing, 0));
    free(forms);
    return result;
}

CFArrayRef TqLanguagesCopyPreferred(void) {
    CFPropertyListRef chosen = CFPreferencesCopyAppValue(CFSTR("AppleLanguages"), kCFPreferencesCurrentApplication);
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    if (chosen && CFGetTypeID(chosen) == CFArrayGetTypeID())
        for (CFIndex i = 0; i < CFArrayGetCount(chosen); i++)
            if (CFGetTypeID(CFArrayGetValueAtIndex(chosen, i)) == CFStringGetTypeID())
                CFArrayAppendValue(result, CFArrayGetValueAtIndex(chosen, i));
    if (chosen)
        CFRelease(chosen);
    if (CFArrayGetCount(result))
        return result;
    const char *variables[] = {"LC_ALL", "LC_MESSAGES", "LANG"};
    for (int i = 0; i < 3; i++) {
        const char *value = getenv(variables[i]);
        if (!value || !*value)
            continue;
        if (strncmp(value, "C", 1) || (value[1] && value[1] != '.')) { /* fr_CA.UTF-8 is fr-CA */
            CFStringRef name = CFStringCreateWithBytes(NULL, (const UInt8 *)value, (CFIndex)strcspn(value, ".@"), kCFStringEncodingUTF8, false);
            CFMutableStringRef language = name ? CFStringCreateMutableCopy(NULL, 0, name) : NULL;
            if (language) {
                CFStringFindAndReplace(language, CFSTR("_"), CFSTR("-"), CFRangeMake(0, CFStringGetLength(language)), 0);
                if (!CFEqual(language, CFSTR("POSIX")))
                    CFArrayAppendValue(result, language);
                CFRelease(language);
            }
            if (name)
                CFRelease(name);
        }
        break; /* the first that is set decides */
    }
    if (!CFArrayGetCount(result))
        CFArrayAppendValue(result, CFSTR("en"));
    return result;
}
