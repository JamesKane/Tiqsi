/* SPDX-License-Identifier: BSD-2-Clause */
/* The rules of a time zone, from a file in the form TZif (docs/lld/calendars.md §1). Times are seconds since 1970. */
#ifndef TQ_ZONE_H
#define TQ_ZONE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "TqInternal.h"

typedef struct TqZoneRules TqZoneRules;

/* NULL if the bytes are not such a file, or are damaged. */
TQ_SHARED TqZoneRules *TqZoneParse(const uint8_t *bytes, size_t length);
TQ_SHARED void TqZoneRulesEnd(TqZoneRules *rules);

typedef struct {
    int32_t offset; /* seconds east of Greenwich */
    int32_t saving; /* how much of it is daylight saving */
    bool daylight;
} TqZoneMoment;
TQ_SHARED TqZoneMoment TqZoneAt(const TqZoneRules *rules, int64_t time);
/* False if nothing changes after this. */
TQ_SHARED bool TqZoneNext(const TqZoneRules *rules, int64_t after, int64_t *next);

#endif
