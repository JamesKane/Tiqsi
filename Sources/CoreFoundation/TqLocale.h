/* SPDX-License-Identifier: BSD-2-Clause */
/* What other files use of locales (docs/lld/locale-seam.md §3). */
#ifndef TQ_LOCALE_H
#define TQ_LOCALE_H

#include "TqInternal.h"
#include "TqLocaleData.h"
#include "TqText.h"

/* One for each identifier. It is never changed and never ends. */
typedef struct TqLocale TqLocale;

/* For an identifier in any form. Not retained. */
TqLocale *TqLocaleNamed(CFStringRef identifier);
/* For any object that is a locale, also a program's own. NULL if it is none, such as a dictionary. */
TqLocale *TqLocaleOf(CFTypeRef locale);
TqLocale *TqLocaleCurrent(void);
const char *TqLocaleName(const TqLocale *locale);
const TqNumberSymbols *TqLocaleNumbers(TqLocale *locale);

/* Copies with room for a zero, cut if it is too long. */
void TqCopyText(char *to, const char *from, size_t size);

/* As TqStringCompare. The locale may be NULL. */
CFComparisonResult TqCompareInLocale(CFStringRef a, CFRange range, CFStringRef b, CFOptionFlags options, TqLocale *locale);
/* TqTurkic if case is to be ignored as this locale does it. */
CFOptionFlags TqOptionsInLocale(CFOptionFlags options, TqLocale *locale);
/* NULL if the locale changes case as all do. */
CFStringRef TqCreateInCase(CFStringRef string, TqLocaleCase to, TqLocale *locale);
/* A number that the C library wrote for the conversion, as the locale writes it (§6 there). */
void TqPutNumberInLocale(TqUnits *text, const char *number, size_t length, size_t width, bool left, TqLocale *locale);

#endif
