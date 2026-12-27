/* SPDX-License-Identifier: BSD-2-Clause */
/* What NSDateFormatter asks of its CFDateFormatter besides the public functions (docs/lld/formatters.md §4). */
#ifndef TQ_DATE_FORMATTER_H
#define TQ_DATE_FORMATTER_H

#include <CoreFoundation/CFDateFormatter.h>

#include "TqInternal.h"

/* 1 January 1950: two digits of a year mean one of the hundred from then on. */
#define TqTwoDigitStart (-1609459200.0)

TQ_SHARED CFDateFormatterRef TqDateFormatterCopy(CFDateFormatterRef formatter);
TQ_SHARED CFStringRef TqDateFormatterCopyFormat(CFDateFormatterRef formatter);
/* The pattern is that of the styles again. */
TQ_SHARED void TqDateFormatterSetStyles(CFDateFormatterRef formatter, CFIndex date_style, CFIndex time_style);
/* The current one for NULL. */
TQ_SHARED void TqDateFormatterSetLocale(CFDateFormatterRef formatter, CFLocaleRef locale);

#endif
