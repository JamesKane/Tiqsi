/* SPDX-License-Identifier: BSD-2-Clause */
/* Cases with known results, for tools/test-harness. This is the one place where a failing case is right. */
#include "../tq.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

TEST(passes, "nothing") {
    EXPECT(true);
    EXPECT_INT(-1, -1);
    EXPECT_REAL(0.1 + 0.2, 0.3, 1e-9);
    EXPECT_BYTES("ab", 2, "ab", 2);
    EXPECT_CSTR(NULL, NULL);
}

TEST(fails_twice, "nothing") {
    tq_note("a note with a\ttab");
    EXPECT_INT(1, 2);
    EXPECT_CSTR("a", "b");
}

TEST(leaves_at_require, "nothing") {
    REQUIRE(1 == 2);
    EXPECT(!"reached");
}

TEST(crashes, "nothing") {
    puts("said before the crash");
    fflush(stdout);
    abort();
}

TEST(runs_after_a_crash, "nothing") {
    EXPECT(true);
}

TEST(hangs, "nothing") {
    for (;;)
        pause();
}

TEST(takes_too_long, "nothing") {
    usleep(200000);
}

TEST(is_left_out, "nothing", LEFT_OUT(TQ_ORACLE, SEAM), LEFT_OUT(TQ_MACHO, SEAM), LEFT_OUT(TQ_ELF, SEAM)) {
    EXPECT(!"run");
}

CHILD(answers) {
    char line[16] = "";
    if (argc != 1 || strcmp(argv[0], "argument") != 0 || !fgets(line, sizeof line, stdin))
        return 9;
    printf("<%s>", line);
    return 7;
}

TEST(has_a_child, "nothing") {
    tq_process child = tq_child("answers", "argument", NULL);
    EXPECT_INT(write(child.input, "hola", 4), 4);
    close(child.input);
    child.input = -1;
    char answer[16] = "";
    EXPECT_INT(read(child.output, answer, sizeof answer - 1), 6);
    EXPECT_CSTR(answer, "<hola>");
    EXPECT_INT(tq_finish(&child), 7);
}

TEST(has_a_scratch_folder, "nothing") {
    EXPECT_INT(access(tq_scratch(), W_OK), 0);
}

#ifdef __APPLE__
TEST(loads_apples_library, "nothing") {
    EXPECT(dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW) != NULL);
}
#endif
