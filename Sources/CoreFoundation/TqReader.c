/* SPDX-License-Identifier: BSD-2-Clause */
/* Reading any string and collecting text (docs/lld/string-storage.md §4). */
#include <stdlib.h>

#include "TqText.h"

void TqReaderOpen(TqReader *reader, CFStringRef string) {
    reader->string = string;
    reader->ours = TqStringGetCharacters(string, &reader->direct);
    reader->length = reader->ours ? reader->direct.length : TqSendLength(string);
    reader->start = reader->held = 0;
}

UniChar TqReaderFill(TqReader *reader, CFIndex index) {
    /* So that reading backwards does not fill at every step. */
    CFIndex start = index < reader->start ? index - TqReaderSize + 8 : index;
    if (start < 0)
        start = 0;
    CFIndex held = reader->length - start < TqReaderSize ? reader->length - start : TqReaderSize;
    TqSendGetCharacters(reader->string, CFRangeMake(start, held), reader->buffer);
    reader->start = start;
    reader->held = held;
    return reader->buffer[index - start];
}

uint32_t TqReadUnit(void *reader, long index) {
    return TqRead(reader, index);
}

void TqReadUnits(TqReader *reader, CFRange range, UniChar *units) {
    if (!reader->ours) {
        if (range.length)
            TqSendGetCharacters(reader->string, range, units);
    } else if (reader->direct.units) {
        memcpy(units, reader->direct.units + range.location, (size_t)range.length * sizeof *units);
    } else {
        for (CFIndex i = 0; i < range.length; i++)
            units[i] = reader->direct.bytes[range.location + i];
    }
}

void TqUnitsBegin(TqUnits *text) {
    text->units = text->inside;
    text->length = 0;
    text->capacity = TqReaderSize;
}

void TqUnitsEnd(TqUnits *text) {
    if (text->units != text->inside)
        free(text->units);
}

UniChar *TqUnitsRoom(TqUnits *text, CFIndex count) {
    if (count > text->capacity - text->length) {
        CFIndex capacity = text->capacity * 2;
        if (capacity - text->length < count)
            capacity = text->length + count;
        bool inside = text->units == text->inside;
        UniChar *moved = capacity < INTPTR_MAX / 2 ? realloc(inside ? NULL : text->units, (size_t)capacity * sizeof *moved) : NULL;
        if (!moved)
            TqFail("no memory for a text of %ld characters", capacity);
        if (inside)
            memcpy(moved, text->inside, (size_t)text->length * sizeof *moved);
        text->units = moved;
        text->capacity = capacity;
    }
    return text->units + text->length;
}

void TqUnitsPut(TqUnits *text, uint32_t character) {
    text->length += TqPutUnits(character, TqUnitsRoom(text, 2));
}

void TqUnitsPutRange(TqUnits *text, TqReader *reader, CFRange range) {
    TqReadUnits(reader, range, TqUnitsRoom(text, range.length));
    text->length += range.length;
}
