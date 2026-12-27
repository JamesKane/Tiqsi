/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of the CoreFoundation library use of each other. */
#ifndef TQ_INTERNAL_H
#define TQ_INTERNAL_H

#include <CoreFoundation/CoreFoundation.h>

enum {
    TqTypeObject = 1, /* an object whose class stands for no CoreFoundation type */
    TqTypeString,
};

/* The characters of a string that is an instance of one of our concrete classes. */
typedef struct {
    CFIndex length;
    const uint8_t *bytes;  /* ASCII, or NULL if the string is in units */
    const UniChar *units;
    uint8_t unpacked[8];   /* where bytes points for a packed string */
} TqCharacters;

/* False if the string's class is not one of ours; then it is reached by its methods
   (docs/designs/libraries.md §4). The result points into characters: do not copy it. */
bool TqStringGetCharacters(CFTypeRef string, TqCharacters *characters);

static inline UniChar TqCharacterAt(const TqCharacters *characters, CFIndex index) {
    return characters->bytes ? characters->bytes[index] : characters->units[index];
}

/* The messages that stand for functions, for an object whose class is not ours. */
CFTypeID TqSendTypeID(CFTypeRef object);
CFIndex TqSendLength(CFTypeRef string);
UniChar TqSendCharacterAtIndex(CFTypeRef string, CFIndex index);

/* What libobjc2 leaves to Foundation. Called before any code of a program can run. */
void TqSetRuntimeHooks(void);

/* Ends the process with a message. For what cannot be reported in another way. */
_Noreturn void TqFail(const char *format, ...) __attribute__((format(printf, 1, 2)));

#endif
