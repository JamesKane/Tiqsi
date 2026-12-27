/* SPDX-License-Identifier: BSD-2-Clause */
/* A C frame with something to clean up. */
#include "frames.h"

int cleaned;

static void clean(int *unused) {
    (void)unused;
    cleaned++;
}

void through_c(void (*function)(void)) {
    __attribute__((cleanup(clean))) int guarded = 0;
    (void)guarded;
    function();
}
