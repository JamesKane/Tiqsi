/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqInternal.h"

CFTypeID CFStringGetTypeID(void) {
    return TqTypeString;
}

CFIndex CFStringGetLength(CFStringRef string) {
    TqCharacters characters;
    return TqStringGetCharacters(string, &characters) ? characters.length : TqSendLength(string);
}

UniChar CFStringGetCharacterAtIndex(CFStringRef string, CFIndex index) {
    TqCharacters characters;
    if (!TqStringGetCharacters(string, &characters))
        return TqSendCharacterAtIndex(string, index);
    if (index < 0 || index >= characters.length)
        TqFail("CFStringGetCharacterAtIndex(): index %ld of a string of length %ld", index, characters.length);
    return TqCharacterAt(&characters, index);
}
