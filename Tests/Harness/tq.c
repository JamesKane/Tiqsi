/* SPDX-License-Identifier: BSD-2-Clause */
/* The part of the harness that is in each test executable (docs/lld/harness.md §3). */
#include "tq.h"

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <sys/sysctl.h>
#endif

extern char **environ;

static tq_case *cases;
static tq_case *current;
static int report = STDOUT_FILENO;
static const char *executable;
static bool failed;
static bool in_child;

void tq_add(tq_case *entry) {
    tq_case **place = &cases;
    while (*place) {
        int order = strcmp((*place)->file, entry->file);
        if (order > 0 || (order == 0 && (*place)->line > entry->line))
            break;
        place = &(*place)->next;
    }
    entry->next = *place;
    *place = entry;
}

/* One line, by one write, so that it is there if the next statement ends the process. */
static void say(const char *kind, const char *const fields[], int count) {
    char line[8192];
    size_t used = (size_t)snprintf(line, sizeof line, "%s", kind);
    for (int i = 0; i < count; i++) {
        line[used++] = '\t';
        for (const char *c = fields[i]; *c && used < sizeof line - 16; c++) {
            const char *escape = *c == '\t' ? "\\t" : *c == '\n' ? "\\n" : *c == '\\' ? "\\\\" : NULL;
            if (escape) {
                line[used++] = escape[0];
                line[used++] = escape[1];
            } else {
                line[used++] = *c;
            }
        }
        if (used >= sizeof line - 16)
            break;
    }
    line[used++] = '\n';
    for (size_t sent = 0; sent < used;) {
        ssize_t n = write(report, line + sent, used - sent);
        if (n < 0 && errno != EINTR)
            _exit(125);
        if (n > 0)
            sent += (size_t)n;
    }
}

#define SAY(kind, ...) \
    say(kind, (const char *const[]){__VA_ARGS__}, (int)(sizeof((const char *const[]){__VA_ARGS__}) / sizeof(char *)))

static const char *full_name(const tq_case *entry) {
    static char name[512];
    snprintf(name, sizeof name, "%s.%s", TQ_SUBJECT, entry->name);
    return name;
}

static void fail(const char *file, int line, const char *format, ...) __attribute__((format(printf, 3, 4)));
static void fail(const char *file, int line, const char *format, ...) {
    char text[4096], place[1024];
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(text, sizeof text, format, arguments);
    va_end(arguments);
    snprintf(place, sizeof place, "%s:%d", file, line);
    failed = true;
    if (in_child)
        fprintf(stderr, "%s: %s\n", place, text);
    else
        SAY("fail", full_name(current), place, text);
}

bool tq_truth(bool held, const char *text, const char *file, int line) {
    if (!held)
        fail(file, line, "%s", text);
    return held;
}

bool tq_int(long long a, long long b, const char *text, const char *file, int line) {
    if (a != b)
        fail(file, line, "%s: %lld and %lld", text, a, b);
    return a == b;
}

bool tq_uint(unsigned long long a, unsigned long long b, const char *text, const char *file, int line) {
    if (a != b)
        fail(file, line, "%s: %llu and %llu", text, a, b);
    return a == b;
}

bool tq_pointer(const void *a, const void *b, const char *text, const char *file, int line) {
    if (a != b)
        fail(file, line, "%s: %p and %p", text, a, b);
    return a == b;
}

bool tq_real(double a, double b, double tolerance, const char *text, const char *file, int line) {
    bool held = a == b || (isnan(a) && isnan(b)) || fabs(a - b) <= tolerance;
    if (!held)
        fail(file, line, "%s: %.17g and %.17g", text, a, b);
    return held;
}

bool tq_bytes(const void *a, size_t na, const void *b, size_t nb, const char *text, const char *file, int line) {
    const unsigned char *x = a, *y = b;
    size_t shorter = na < nb ? na : nb;
    for (size_t i = 0; i < shorter; i++)
        if (x[i] != y[i]) {
            fail(file, line, "%s: byte %zu is %02x and %02x (of %zu and %zu)", text, i, x[i], y[i], na, nb);
            return false;
        }
    if (na != nb)
        fail(file, line, "%s: %zu and %zu bytes, alike as far as the shorter goes", text, na, nb);
    return na == nb;
}

bool tq_cstring(const char *a, const char *b, const char *text, const char *file, int line) {
    bool held = a == b || (a && b && strcmp(a, b) == 0);
    if (!held)
        fail(file, line, "%s: \"%s\" and \"%s\"", text, a ? a : "(NULL)", b ? b : "(NULL)");
    return held;
}

void tq_note(const char *format, ...) {
    char text[4096];
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(text, sizeof text, format, arguments);
    va_end(arguments);
    if (in_child)
        fprintf(stderr, "%s\n", text);
    else
        SAY("note", full_name(current), text);
}

int tq_behaves_as(void) {
#ifdef __APPLE__
    if (TQ_CONFIGURATION == TQ_ORACLE) {
        char version[64] = "";
        size_t size = sizeof version;
        sysctlbyname("kern.osproductversion", version, &size, NULL, 0);
        return atoi(version);
    }
#endif
    return 14;
}

const char *tq_scratch(void) {
    static char path[1024];
    static const tq_case *made_for;
    if (made_for == current && path[0])
        return path;
    const char *parent = getenv("TQ_SCRATCH");
    if (parent) {
        snprintf(path, sizeof path, "%s/%s", parent, full_name(current));
        if (mkdir(path, 0700) != 0 && errno != EEXIST)
            fail(__FILE__, __LINE__, "%s: %s", path, strerror(errno));
    } else {
        const char *temporary = getenv("TMPDIR");
        snprintf(path, sizeof path, "%s/tiqsi.XXXXXX", temporary ? temporary : ".");
        if (!mkdtemp(path))
            fail(__FILE__, __LINE__, "%s: %s", path, strerror(errno));
    }
    made_for = current;
    return path;
}

const void *tq_fixture(const char *name, size_t *length) {
    char path[1024];
    const char *folder = getenv("TQ_FIXTURES");
    snprintf(path, sizeof path, "%s/%s", folder ? folder : "Tests/Fixtures", name);
    *length = 0;
    int file = open(path, O_RDONLY | O_CLOEXEC);
    struct stat status;
    if (file < 0 || fstat(file, &status) != 0) {
        fail(__FILE__, __LINE__, "%s: %s", path, strerror(errno));
        if (file >= 0)
            close(file);
        return NULL;
    }
    size_t size = (size_t)status.st_size, have = 0;
    char *bytes = malloc(size + 1);
    ssize_t n = 1;
    while (bytes && have < size && (n = read(file, bytes + have, size - have)) > 0)
        have += (size_t)n;
    close(file);
    if (!bytes || have != size) {
        fail(__FILE__, __LINE__, "%s: read %zu of %zu bytes", path, have, size);
        free(bytes);
        return NULL;
    }
    bytes[size] = 0;
    *length = size;
    return bytes;
}

tq_process tq_child(const char *name, ...) {
    char *argv[32] = {(char *)executable, "--child", (char *)name};
    int argc = 3;
    va_list arguments;
    va_start(arguments, name);
    while (argc < 31 && (argv[argc] = va_arg(arguments, char *)))
        argc++;
    va_end(arguments);
    argv[argc] = NULL;

    tq_process process = {-1, -1, -1};
    int in[2], out[2];
    if (pipe(in) != 0)
        goto failure;
    if (pipe(out) != 0) {
        close(in[0]);
        close(in[1]);
        goto failure;
    }
    fcntl(in[1], F_SETFD, FD_CLOEXEC);
    fcntl(out[0], F_SETFD, FD_CLOEXEC);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, in[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, out[1], STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&actions, in[0]);
    posix_spawn_file_actions_addclose(&actions, out[1]);
    int error = posix_spawn(&process.pid, executable, &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(in[0]);
    close(out[1]);
    if (error) {
        close(in[1]);
        close(out[0]);
        process.pid = -1;
        errno = error;
        goto failure;
    }
    process.input = in[1];
    process.output = out[0];
    return process;

failure:
    fail(__FILE__, __LINE__, "the child %s: %s", name, strerror(errno));
    return process;
}

int tq_finish(tq_process *process) {
    if (process->input >= 0)
        close(process->input);
    if (process->output >= 0)
        close(process->output);
    process->input = process->output = -1;
    if (process->pid < 0)
        return -1;
    int status;
    pid_t ended;
    while ((ended = waitpid(process->pid, &status, 0)) < 0 && errno == EINTR)
        ;
    process->pid = -1;
    return ended > 0 && WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

/* A macho process holds none of Apple's two libraries (docs/requirements/oracle.md §2). Looked at after
   each case, so that the case which loaded one is known. */
static void check_images(void) {
#ifdef __APPLE__
    if (TQ_CONFIGURATION != TQ_MACHO)
        return;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *image = _dyld_get_image_name(i);
        if (image && (strncmp(image, "/System/Library/Frameworks/CoreFoundation.framework/", 52) == 0 ||
                      strncmp(image, "/System/Library/Frameworks/Foundation.framework/", 48) == 0))
            fail(current->file, current->line, "Apple's library is loaded: %s", image);
    }
#endif
}

static void run(tq_case *entry) {
    static const char *const reasons[] = {"", "the platform seam differs", "the compiler lays out no such constant",
                                          "the service does not exist there"};
    current = entry;
    failed = false;
    SAY("begin", full_name(entry));
    tq_reason reason = entry->left_out[TQ_CONFIGURATION];
    if (reason != TQ_IN) {
        SAY("end", full_name(entry), "left-out", "0", reasons[reason]);
        return;
    }
    struct timespec from, to;
    clock_gettime(CLOCK_MONOTONIC, &from);
    entry->run();
    clock_gettime(CLOCK_MONOTONIC, &to);
    check_images();
    char microseconds[32];
    snprintf(microseconds, sizeof microseconds, "%lld",
             (long long)(to.tv_sec - from.tv_sec) * 1000000 + (to.tv_nsec - from.tv_nsec) / 1000);
    SAY("end", full_name(entry), failed ? "fail" : "pass", microseconds);
}

static bool wanted(const tq_case *entry, int argc, char **argv) {
    for (int i = 0; i < argc; i++)
        if (strcmp(argv[i], full_name(entry)) == 0)
            return true;
    return argc == 0;
}

int main(int argc, char **argv) {
    executable = argv[0];
    if (argc > 2 && strcmp(argv[1], "--child") == 0) {
        in_child = true;
        for (tq_case *entry = cases; entry; entry = entry->next)
            if (entry->child && strcmp(entry->name, argv[2]) == 0) {
                current = entry;
                int status = entry->child(argc - 3, argv + 3);
                return failed && status == 0 ? 1 : status;
            }
        fprintf(stderr, "no child %s\n", argv[2]);
        return 126;
    }

    const char *descriptor = getenv("TQ_REPORT");
    if (descriptor) {
        report = atoi(descriptor);
        fcntl(report, F_SETFD, FD_CLOEXEC);
        unsetenv("TQ_REPORT");
    }
    if (argc > 1 && strcmp(argv[1], "--list") == 0) {
        for (tq_case *entry = cases; entry; entry = entry->next)
            if (entry->run)
                SAY("case", full_name(entry), entry->about);
        return 0;
    }

    const char *after = NULL;
    argc--, argv++;
    if (argc > 1 && strcmp(argv[0], "--after") == 0) {
        after = argv[1];
        argc -= 2, argv += 2;
    }
    int count = 0;
    for (tq_case *entry = cases; entry; entry = entry->next) {
        if (!entry->run)
            continue;
        if (after) {
            if (strcmp(after, full_name(entry)) == 0)
                after = NULL;
            continue;
        }
        if (wanted(entry, argc, argv)) {
            run(entry);
            count++;
        }
    }
    char total[16];
    snprintf(total, sizeof total, "%d", count);
    SAY("done", total);
    return 0;
}
