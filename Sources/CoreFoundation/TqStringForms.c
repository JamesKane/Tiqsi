/* SPDX-License-Identifier: BSD-2-Clause */
/* The forms in which a string of ours is stored: the compiler's three (docs/lld/constants.md §2) and that of
   one made while running. */
#include <string.h>

#include "TqConstants.h"
#include "TqInternal.h"
#include "TqRuntime.h"

TQ_DECLARE_CLASS(TqCFConstantString);
TQ_DECLARE_CLASS(TqMadeString);
#if TQ_HAS_PACKED_STRINGS
TQ_DECLARE_CLASS(TqPackedString);
TQ_DECLARE_CLASS(NSConstantString);
#endif

typedef struct {
    TqInstance base;
    CFIndex length;
    uint8_t bytes[]; /* ASCII */
} TqMadeStringLayout;

CFStringRef TqStringCreateASCII(const char *characters, size_t length) {
    TqMadeStringLayout *string =
        TqCreate(NULL, TQ_CLASS_ADDRESS(TqMadeString), TqTypeString, sizeof *string + length + 1);
    if (!string)
        TqFail("no memory for a string of %zu characters", length);
    string->length = (CFIndex)length;
    memcpy(string->bytes, characters, length);
    return (CFStringRef)string;
}

bool TqStringGetCharacters(CFTypeRef string, TqCharacters *characters) {
    void *class = object_getClass((id)string);
    characters->bytes = NULL;
    characters->units = NULL;

    if (class == TQ_CLASS_ADDRESS(TqCFConstantString)) {
        const TqCFConstantStringLayout *layout = string;
        characters->length = layout->length;
        if (layout->flags & TqCFConstantStringIsUnits)
            characters->units = layout->characters;
        else
            characters->bytes = layout->characters;
        return true;
    }
#if TQ_HAS_PACKED_STRINGS
    if (class == TQ_CLASS_ADDRESS(TqPackedString)) {
        uintptr_t packed = (uintptr_t)string;
        characters->length = (packed >> 3) & 0x1F;
        for (CFIndex i = 0; i < characters->length; i++)
            characters->unpacked[i] = (packed >> (57 - 7 * i)) & 0x7F;
        characters->bytes = characters->unpacked;
        return true;
    }
    if (class == TQ_CLASS_ADDRESS(NSConstantString)) {
        const TqRuntimeConstantStringLayout *layout = string;
        characters->length = layout->length;
        switch (layout->flags & TqRuntimeConstantStringForm) {
        case TqRuntimeConstantStringASCII: characters->bytes = layout->characters; break;
        case TqRuntimeConstantStringUnits: characters->units = layout->characters; break;
        default: TqFail("a constant string of an unknown form, flags %#x", layout->flags);
        }
        return true;
    }
#endif
    if (class == TQ_CLASS_ADDRESS(TqMadeString)) {
        const TqMadeStringLayout *layout = string;
        characters->length = layout->length;
        characters->bytes = layout->bytes;
        return true;
    }
    return false;
}
