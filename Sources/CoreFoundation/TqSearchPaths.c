/* SPDX-License-Identifier: BSD-2-Clause */
/* Where things are (docs/requirements/binary-interface.md §8, docs/lld/files.md §6). */
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqFolders.h"
#include "TqSystem.h"
#include "TqText.h"

/* A domain is 0 for the person's, 1 for this machine's, 2 for the network's and 3 for the system's folders. */

static void add(CFMutableArrayRef list, const char *start, const char *rest) {
    CFStringRef path = CFStringCreateWithFormat(NULL, NULL, CFSTR("%s%s"), start, rest);
    CFArrayAppendValue(list, path);
    CFRelease(path);
}

#ifdef __APPLE__

static const char *const all_applications[] = {"/Applications", "/Applications/Utilities", "/Developer/Applications", "/Applications/Demos"};
/* The places of a kind, by domain; NULL if it has none there. */
static const struct {
    const char *in[4];
} places[] = {
    [1] = {{"~/Applications", "/Applications", "/Network/Applications", "/System/Applications"}},
    [2] = {{"~/Applications/Demos", "/Applications/Demos", "/Network/Applications/Demos", "/Applications/Demos"}},
    [3] = {{"~/Developer/Applications", "/Developer/Applications", "/Network/Developer/Applications", "/Developer/Applications"}},
    [4] = {{"~/Applications/Utilities", "/Applications/Utilities", "/Network/Applications/Utilities", "/System/Applications/Utilities"}},
    [5] = {{"~/Library", "/Library", "/Network/Library", "/System/Library"}},
    [6] = {{"~/Developer", "/Developer", "/Network/Developer", "/Developer"}},
    [7] = {{NULL, "/Users", "/Network/Users", NULL}},
    [8] = {{"~/Library/Documentation", "/Library/Documentation", "/Network/Library/Documentation", "/System/Library/Documentation"}},
    [9] = {{"~/Documents"}},
    [10] = {{NULL, NULL, NULL, "/System/Library/CoreServices"}},
    [11] = {{"~/Library/Autosave Information"}},
    [12] = {{"~/Desktop"}},
    [13] = {{"~/Library/Caches", "/Library/Caches", NULL, "/System/Library/Caches"}},
    [14] = {{"~/Library/Application Support", "/Library/Application Support", "/Network/Library/Application Support",
             "/Library/Application Support"}},
    [15] = {{"~/Downloads"}},
    [16] = {{"~/Library/Input Methods", "/Library/Input Methods", "/Network/Library/Input Methods", "/System/Library/Input Methods"}},
    [17] = {{"~/Movies"}},
    [18] = {{"~/Music"}},
    [19] = {{"~/Pictures"}},
    [20] = {{NULL, NULL, NULL, "/System/Library/Printers/PPDs"}},
    [21] = {{"~/Public"}},
    [22] = {{"~/Library/PreferencePanes", "/Library/PreferencePanes", NULL, "/System/Library/PreferencePanes"}},
    [102] = {{"~/.Trash", "~/.Trash"}},
};
static const char *place(unsigned long kind, int domain) { return kind < sizeof places / sizeof *places ? places[kind].in[domain] : NULL; }

static void folders(CFMutableArrayRef list, unsigned long kind, int domain) {
    static const char *const starts[] = {"~", "", "/Network", "/System"};
    if (kind == 100) {
        for (int i = 0; i < 4; i++)
            add(list, starts[domain], all_applications[i]);
    } else if (kind == 101) {
        add(list, starts[domain], "/Library");
        add(list, domain == 3 ? "" : starts[domain], "/Developer");
    } else if (kind == 23 && domain == 0) {
        CFStringRef name = TqProcessNameCopy();
        CFStringRef path = CFStringCreateWithFormat(NULL, NULL, CFSTR("~/Library/Application Scripts/%@"), name);
        CFArrayAppendValue(list, path);
        CFRelease(path);
        CFRelease(name);
    } else if (place(kind, domain)) {
        add(list, place(kind, domain), "");
    }
}

#else

/* The folder that a variable of the XDG base directories names, or what stands for it. */
static const char *base(const char *variable, const char *otherwise) {
    const char *path = getenv(variable);
    return path && *path == '/' ? path : otherwise;
}
#define DATA base("XDG_DATA_HOME", "~/.local/share")

/* A line XDG_NAME_DIR="$HOME/Name" of user-dirs.dirs. */
static bool said(CFMutableArrayRef list, const char *name) {
    char path[4096];
    const char *home = getenv("HOME"), *folder = base("XDG_CONFIG_HOME", NULL);
    if (!folder && !home)
        return false;
    snprintf(path, sizeof path, "%s%s/user-dirs.dirs", folder ? folder : home, folder ? "" : "/.config");
    FILE *file = fopen(path, "re");
    bool found = false;
    while (file && !found && fgets(path, sizeof path, file)) {
        size_t length = strlen(name);
        if (strncmp(path, "XDG_", 4) || strncmp(path + 4, name, length) || strncmp(path + 4 + length, "_DIR=\"", 6))
            continue;
        char *value = path + 4 + length + 6, *end = strrchr(value, '"');
        if (!end)
            continue;
        *end = 0;
        if (!strncmp(value, "$HOME", 5) && (value[5] == '/' || !value[5]))
            add(list, "~", value + 5), found = true;
        else if (*value == '/')
            add(list, value, ""), found = true;
    }
    if (file)
        fclose(file);
    return found;
}
static void own(CFMutableArrayRef list, const char *name, const char *otherwise) {
    if (!said(list, name))
        add(list, otherwise, "");
}

static void folders(CFMutableArrayRef list, unsigned long kind, int domain) {
    static const char *const applications[] = {"~/Applications", "/usr/local/Applications", NULL, "/System/Applications"};
    static const char *const shared[] = {NULL, "/usr/local/share", NULL, "/usr/share"};
    if (kind == 1 || kind == 100) {
        if (applications[domain])
            add(list, applications[domain], "");
    } else if (kind == 4) {
        if (applications[domain])
            add(list, applications[domain], "/Utilities");
    } else if (kind == 7) {
        if (domain == 1)
            add(list, "/home", "");
    } else if (kind == 10) {
        if (domain == 3)
            add(list, "/System/Library/CoreServices", "");
    } else if (kind == 13 && domain) {
        if (domain == 1)
            add(list, "/var/cache", "");
    } else if (domain) {
        const char *in = kind == 8 ? "/doc" : kind == 5 || kind == 14 || kind == 101 ? "" : NULL;
        if (shared[domain] && in)
            add(list, shared[domain], in);
    } else {
        switch (kind) {
        case 5:
        case 14:
        case 101:
            add(list, DATA, "");
            break;
        case 8:
            add(list, DATA, "/doc");
            break;
        case 9:
            own(list, "DOCUMENTS", "~/Documents");
            break;
        case 11:
            add(list, base("XDG_STATE_HOME", "~/.local/state"), "/Autosave Information");
            break;
        case 12:
            own(list, "DESKTOP", "~/Desktop");
            break;
        case 13:
            add(list, base("XDG_CACHE_HOME", "~/.cache"), "");
            break;
        case 15:
            own(list, "DOWNLOAD", "~/Downloads");
            break;
        case 17:
            own(list, "VIDEOS", "~/Movies");
            break;
        case 18:
            own(list, "MUSIC", "~/Music");
            break;
        case 19:
            own(list, "PICTURES", "~/Pictures");
            break;
        case 21:
            own(list, "PUBLICSHARE", "~/Public");
            break;
        case 102:
            add(list, DATA, "/Trash/files");
            break;
        }
    }
}

#endif

CFArrayRef TqFoldersCopy(unsigned long kind, unsigned long domain) {
    CFMutableArrayRef list = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (int i = 0; i < 4; i++)
        if (domain == 1ul << i)
            folders(list, kind, i);
    return list;
}

CFStringRef TqPreferencesFolderCopy(bool of_all) {
#ifdef __APPLE__
    if (of_all)
        return CFRetain(CFSTR("/Library/Preferences"));
    CFStringRef home = TqHomeFolderCopy(), result = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@/Library/Preferences"), home);
    CFRelease(home);
    return result;
#else
    if (of_all)
        return CFRetain(CFSTR("/usr/local/etc/xdg"));
    const char *folder = base("XDG_CONFIG_HOME", NULL);
    if (folder)
        return CFStringCreateWithFileSystemRepresentation(NULL, folder);
    CFStringRef home = TqHomeFolderCopy(), result = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@/.config"), home);
    CFRelease(home);
    return result;
#endif
}
