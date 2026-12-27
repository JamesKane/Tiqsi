/* SPDX-License-Identifier: BSD-2-Clause */
/* What NSUserDefaults uses of the preferences (docs/lld/preferences.md). */
#ifndef TQ_PREFERENCES_H
#define TQ_PREFERENCES_H

#include <CoreFoundation/CFPreferences.h>

#include "TqInternal.h"

/* The domains that have no file: the arguments, and what was registered. The caller releases each. */
CFDictionaryRef TqArgumentDomainCopy(void);
void TqArgumentDomainSet(CFDictionaryRef domain);
CFDictionaryRef TqRegisteredCopy(void);
void TqRegisteredSet(CFDictionaryRef domain);
void TqRegister(CFDictionaryRef more);

/* The whole search list as one dictionary. */
CFDictionaryRef TqPreferencesCopyAll(CFStringRef application);
/* The domain of the current user and any host. NULL if it has no file. */
CFDictionaryRef TqPreferencesCopyDomain(CFStringRef application);
void TqPreferencesReplaceDomain(CFStringRef application, CFDictionaryRef domain);

/* The value of a text, and whether it is one. */
bool TqTextIsBoolean(CFStringRef text, bool *value);
bool TqTextIsInteger(CFStringRef text, CFIndex *value);

#endif
