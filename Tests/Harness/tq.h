/* SPDX-License-Identifier: BSD-2-Clause */
/* What a test includes (docs/lld/harness.md). Of the library under test it uses nothing. */
#ifndef TQ_H
#define TQ_H

#include <stdbool.h>
#include <stddef.h>
#include <sys/types.h>

#ifdef __cplusplus
#error "The cases are in C or Objective-C; a C++ file has functions for them."
#endif

typedef enum { TQ_ORACLE, TQ_MACHO, TQ_ELF, TQ_CONFIGURATIONS } tq_configuration;

/* The reasons of docs/requirements/oracle.md §5. There is no other. */
typedef enum { TQ_IN, TQ_SEAM, TQ_NOT_LAID_OUT, TQ_NO_SERVICE } tq_reason;

typedef struct tq_case {
    const char *name;
    const char *about; /* the documented method or function; NULL for a CHILD */
    const char *file;
    int line;
    void (*run)(void);
    int (*child)(int argc, char **argv);
    tq_reason left_out[TQ_CONFIGURATIONS];
    struct tq_case *next;
} tq_case;

void tq_add(tq_case *entry);

#ifdef __OBJC__
/* The runtime's functions open this pool, and no class of the library. */
#define TQ_CALL(name) @autoreleasepool { tq_test_##name(); }
#else
#define TQ_CALL(name) tq_test_##name();
#endif

/* TEST(name, "what it is about") { ... }, with LEFT_OUT(...) as a third argument where it applies. */
#define TEST(name, about, ...)                                                                      \
    static void tq_test_##name(void);                                                               \
    static void tq_run_##name(void) { TQ_CALL(name) }                                               \
    __attribute__((constructor)) static void tq_add_##name(void) {                                  \
        static tq_case entry = {#name, about, __FILE__, __LINE__, tq_run_##name, NULL, {__VA_ARGS__}, NULL}; \
        tq_add(&entry);                                                                             \
    }                                                                                               \
    static void tq_test_##name(void)

#define LEFT_OUT(configuration, reason) [configuration] = TQ_##reason

/* CHILD(name) { ... } is what tq_child(name, ...) runs, in a process of its own. It has argc and argv,
   and returns the exit status. */
#define CHILD(name)                                                                                 \
    static int tq_child_##name(int argc, char **argv);                                              \
    __attribute__((constructor)) static void tq_add_child_##name(void) {                            \
        static tq_case entry = {#name, NULL, __FILE__, __LINE__, NULL, tq_child_##name, {TQ_IN}, NULL}; \
        tq_add(&entry);                                                                             \
    }                                                                                               \
    static int tq_child_##name(int argc, char **argv)

/* Each states one thing and reports it if it does not hold. The result says whether it held. */
bool tq_truth(bool held, const char *text, const char *file, int line);
bool tq_int(long long a, long long b, const char *text, const char *file, int line);
bool tq_uint(unsigned long long a, unsigned long long b, const char *text, const char *file, int line);
bool tq_pointer(const void *a, const void *b, const char *text, const char *file, int line);
bool tq_real(double a, double b, double tolerance, const char *text, const char *file, int line);
bool tq_bytes(const void *a, size_t na, const void *b, size_t nb, const char *text, const char *file, int line);
bool tq_cstring(const char *a, const char *b, const char *text, const char *file, int line);

#define EXPECT(...) tq_truth((__VA_ARGS__) ? true : false, #__VA_ARGS__, __FILE__, __LINE__)
#define EXPECT_INT(a, b) tq_int((a), (b), #a " is " #b, __FILE__, __LINE__)
#define EXPECT_UINT(a, b) tq_uint((a), (b), #a " is " #b, __FILE__, __LINE__)
#define EXPECT_PTR(a, b) tq_pointer((const void *)(a), (const void *)(b), #a " is " #b, __FILE__, __LINE__)
#define EXPECT_REAL(a, b, tolerance) tq_real((a), (b), (tolerance), #a " is " #b, __FILE__, __LINE__)
#define EXPECT_BYTES(a, na, b, nb) tq_bytes((a), (na), (b), (nb), #a " is " #b, __FILE__, __LINE__)
#define EXPECT_CSTR(a, b) tq_cstring((a), (b), #a " is " #b, __FILE__, __LINE__)
#define REQUIRE(...)                                                                                \
    do {                                                                                            \
        if (!EXPECT(__VA_ARGS__))                                                                   \
            return;                                                                                 \
    } while (0)

#ifdef __OBJC__
/* The object that the statement throws, or nil. */
#define CAUGHT(...)                                                                                 \
    ({                                                                                              \
        id tq_caught = nil;                                                                         \
        @try { __VA_ARGS__; } @catch (id tq_thrown) { tq_caught = tq_thrown; }                      \
        tq_caught;                                                                                  \
    })
#endif

/* A line that is shown if the case fails. */
void tq_note(const char *format, ...) __attribute__((format(printf, 1, 2)));

/* The major release of macOS whose behaviour is expected. */
int tq_behaves_as(void);

/* A folder of this case's own. */
const char *tq_scratch(void);

/* The bytes of a file below Tests/Fixtures, or NULL and a failure. They live as long as the process. */
const void *tq_fixture(const char *name, size_t *length);

typedef struct {
    pid_t pid;
    int input;  /* what is written here the child reads */
    int output; /* what the child writes is read here */
} tq_process;

/* Starts this executable again to run CHILD(name). The arguments end with a NULL. */
tq_process tq_child(const char *name, ...) __attribute__((sentinel));

/* Closes the pipes that are still open (not -1), waits, and gives the exit status, or -1 for a signal. */
int tq_finish(tq_process *process);

#endif
