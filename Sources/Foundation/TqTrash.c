/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqTrash.h"

#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "TqFiles.h"
#include "TqFolders.h"

/* name, name 2, name 3: before the extension if it has one. */
static bool number_name(char *result, size_t size, const char *name, int number) {
    const char *dot = strrchr(name, '.');
    int stem = dot && dot != name ? (int)(dot - name) : (int)strlen(name);
    int length = number == 1 ? snprintf(result, size, "%s", name) : snprintf(result, size, "%.*s %d%s", stem, name, number, name + stem);
    return length > 0 && (size_t)length < size;
}

#ifdef __APPLE__

int TqTrashClaim(const char *path, char place[PATH_MAX], char note[PATH_MAX]) {
    char home[PATH_MAX], name[NAME_MAX + 1];
    struct stat found;
    CFStringRef folder = TqHomeFolderCopy();
    bool good = TqFilePath(folder, home);
    CFRelease(folder);
    *note = 0;
    if (!good || strlen(home) + sizeof "/.Trash" > sizeof home)
        return ENAMETOOLONG;
    strcat(home, "/.Trash");
    if (mkdir(home, 0700) && errno != EEXIST)
        return errno;
    for (int number = 1; number < 100000; number++) {
        if (!number_name(name, sizeof name, strrchr(path, '/') + 1, number) || snprintf(place, PATH_MAX, "%s/%s", home, name) >= PATH_MAX)
            return ENAMETOOLONG;
        if (lstat(place, &found) && errno == ENOENT)
            return 0;
    }
    return EEXIST;
}

#else

static int make_folders(char *path) {
    for (char *slash = path + 1; (slash = strchr(slash, '/')); slash++) {
        *slash = 0;
        int failed = mkdir(path, 0700) && errno != EEXIST ? errno : 0;
        *slash = '/';
        if (failed && failed != EACCES && failed != EROFS)
            return failed;
    }
    return mkdir(path, 0700) && errno != EEXIST ? errno : 0;
}

/* The trash of a volume at its top, which must be the person's own folder and no link. */
static bool volume_trash(const char *path, dev_t device, char trash[PATH_MAX], size_t *top) {
    char at[PATH_MAX];
    struct stat found;
    if (snprintf(at, sizeof at, "%s", path) >= (int)sizeof at)
        return false;
    size_t length = strlen(at);
    for (;;) { /* up, until the folder above is on another device */
        char *slash = strrchr(at, '/');
        size_t shorter = slash == at ? 1 : (size_t)(slash - at);
        char kept = at[shorter];
        at[shorter] = 0;
        if (stat(at, &found) || found.st_dev != device) {
            at[shorter] = kept;
            break;
        }
        length = shorter;
        if (shorter == 1)
            break;
    }
    at[length] = 0;
    *top = length == 1 ? 0 : length;
    if (snprintf(trash, PATH_MAX, "%s/.Trash-%ld", length == 1 ? "" : at, (long)getuid()) >= PATH_MAX)
        return false;
    mkdir(trash, 0700);
    return lstat(trash, &found) == 0 && S_ISDIR(found.st_mode) && found.st_uid == getuid() && found.st_dev == device;
}

int TqTrashClaim(const char *path, char place[PATH_MAX], char note[PATH_MAX]) {
    char trash[PATH_MAX], home[PATH_MAX], name[NAME_MAX + 1];
    struct stat own, found;
    const char *data = getenv("XDG_DATA_HOME");
    CFStringRef folder = TqHomeFolderCopy();
    bool good = TqFilePath(folder, home);
    CFRelease(folder);
    if (lstat(path, &own))
        return errno;
    if (!good || snprintf(trash, sizeof trash, "%s%s/Trash", data && *data == '/' ? data : home, data && *data == '/' ? "" : "/.local/share") >=
                     (int)sizeof trash)
        return ENAMETOOLONG;
    int error = make_folders(trash);
    size_t top = 0;
    bool of_home = !error && stat(trash, &found) == 0 && found.st_dev == own.st_dev;
    char other[PATH_MAX];
    if (!of_home && volume_trash(path, own.st_dev, other, &top))
        strcpy(trash, other), error = 0;
    else
        top = 0; /* the home's takes a copy */
    if (error)
        return error;
    size_t length = strlen(trash);
    if (length > PATH_MAX - NAME_MAX - 32)
        return ENAMETOOLONG;
    strcpy(trash + length, "/files");
    if (mkdir(trash, 0700) && errno != EEXIST)
        return errno;
    strcpy(trash + length, "/info");
    if (mkdir(trash, 0700) && errno != EEXIST)
        return errno;
    trash[length] = 0;

    /* The note claims the name. */
    int file = -1;
    for (int number = 1; file < 0; number++) {
        if (number > 100000 || !number_name(name, sizeof name - sizeof ".trashinfo", strrchr(path, '/') + 1, number))
            return ENAMETOOLONG;
        snprintf(note, PATH_MAX, "%s/info/%s.trashinfo", trash, name);
        snprintf(place, PATH_MAX, "%s/files/%s", trash, name);
        if (lstat(place, &found) == 0)
            continue;
        file = open(note, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (file < 0 && errno != EEXIST)
            return errno;
    }
    char when[32];
    time_t now = time(NULL);
    struct tm parts;
    strftime(when, sizeof when, "%Y-%m-%dT%H:%M:%S", localtime_r(&now, &parts));
    char *escaped = TqURLEscapePath(path + (top ? top + 1 : 0));
    char *text = NULL;
    int size = asprintf(&text, "[Trash Info]\nPath=%s\nDeletionDate=%s\n", escaped, when);
    error = size > 0 && write(file, text, (size_t)size) == size ? 0 : errno ? errno : EIO;
    if (close(file) && !error)
        error = errno;
    if (error)
        unlink(note);
    free(text);
    free(escaped);
    return error;
}

#endif
