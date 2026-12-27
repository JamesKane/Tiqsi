/* SPDX-License-Identifier: BSD-2-Clause */
/* What the sources that tools/by-name/make writes need (docs/lld/by-name.md §2). */
#ifndef TQ_BY_NAME_H
#define TQ_BY_NAME_H

#import <Foundation/Foundation.h>
#include <stdbool.h>
#include "TqInternal.h"

/* No header declares what is by name, so nothing declares it before. */
#define TQ_NAMED __attribute__((visibility("default")))
#pragma clang diagnostic ignored "-Wmissing-prototypes"
#pragma clang diagnostic ignored "-Wmissing-variable-declarations"
#pragma clang diagnostic ignored "-Wunused-parameter"
#pragma clang diagnostic ignored "-Wunused-value"
#pragma clang diagnostic ignored "-Wobjc-missing-super-calls"

/* One line on the standard error, the first time for each `said`. */
TQ_SHARED void TqMissing(const char *what, bool *said);
/* The error that says the same. */
TQ_SHARED NSError *TqNotBuilt(void);
/* Calls a completion handler of so many arguments, objects all, on a global queue: the last is TqNotBuilt, the others nil.
   With -1 it has one, an empty array. */
TQ_SHARED void TqAnswerLater(id handler, int arguments);
/* A query that starts, and has found nothing at the next turn of the run loop. */
TQ_SHARED BOOL TqQueryIsEmpty(id query);

#endif
