/* SPDX-License-Identifier: BSD-2-Clause */
/* Binary property lists, read and written (docs/lld/property-lists.md §2, §5). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

#include <stdlib.h>
#include <string.h>

#include "TqPropertyList.h"
#include "TqRuntime.h"

/* ---- References of keyed archives */

typedef struct {
    TqInstance base;
    uint32_t value;
} Reference;
@interface TqArchiveReference : NSObject
@end

id TqArchiveReferenceMake(uint32_t value) {
    Reference *made = TqCreate(NULL, (void *)[TqArchiveReference class], TqTypeArchiveReference, sizeof *made);
    if (!made)
        TqFail("no memory for a reference of an archive");
    made->value = value;
    return (id)made;
}
bool TqArchiveReferenceIs(id object, uint32_t *value) {
    if (object_getClass(object) != [TqArchiveReference class])
        return false;
    *value = ((Reference *)(void *)object)->value;
    return true;
}
@implementation TqArchiveReference
- (CFTypeID)tq_typeID { return TqTypeArchiveReference; }
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSUInteger)hash { return ((Reference *)(void *)self)->value; }
- (NSString *)description { return [NSString stringWithFormat:@"<TqArchiveReference %p>{value = %u}", (void *)self, ((Reference *)(void *)self)->value]; }
- (BOOL)isEqual:(id)other {
    uint32_t value;
    return TqArchiveReferenceIs(other, &value) && value == [self hash];
}
@end

/* ---- Reading */

typedef struct {
    TqListReader *reader;
    uint64_t length;          /* of the objects: where the table of offsets begins */
    uint64_t count;
    const uint8_t *offsets;
    int offset_size, reference_size;
    id *made;                 /* what is shared */
    uint8_t *open;            /* a bit for each container that is being made */
    uint64_t containers;
} Table;

enum { MostContainers = 1 << 24 };

static uint64_t number_at(const uint8_t *bytes, int size) {
    uint64_t value = 0;
    for (int i = 0; i < size; i++)
        value = value << 8 | bytes[i];
    return value;
}

static id read_object(Table *table, uint64_t index);

/* A size that is in the marker or in an integer after it. at is moved past it. */
static bool read_count(Table *table, uint8_t marker, uint64_t *at, uint64_t *count) {
    *count = marker & 15;
    if (*count < 15)
        return true;
    const uint8_t *bytes = table->reader->bytes;
    if (*at >= table->length || bytes[*at] >> 4 != 1 || (bytes[*at] & 15) > 3)
        return false;
    int size = 1 << (bytes[*at] & 15);
    if (table->length - *at - 1 < (uint64_t)size)
        return false;
    *count = number_at(bytes + *at + 1, size);
    *at += 1 + (uint64_t)size;
    return true;
}
static bool fits(const Table *table, uint64_t at, uint64_t count, uint64_t each) {
    return count <= (table->length - at) / each;
}

static id read_leaf(Table *table, uint8_t marker, uint64_t at) {
    TqListReader *reader = table->reader;
    const uint8_t *bytes = reader->bytes;
    uint64_t count;
    int size = 1 << (marker & 7);
    switch (marker >> 4) {
    case 0:
        if (marker == 8 || marker == 9)
            return [[NSNumber alloc] initWithBool:marker == 9];
        break;
    case 1:
        if ((marker & 15) > 4 || !fits(table, at, 1, (uint64_t)size))
            break;
        if (size == 16) {
            uint64_t high = number_at(bytes + at, 8), low = number_at(bytes + at + 8, 8);
            if (high == 0 && low > INT64_MAX)
                return [[NSNumber alloc] initWithUnsignedLongLong:low];
            if (high != 0 && (high != UINT64_MAX || low <= INT64_MAX))
                break;
            return [[NSNumber alloc] initWithLongLong:(int64_t)low];
        }
        return [[NSNumber alloc] initWithLongLong:(int64_t)number_at(bytes + at, size)];
    case 2:
        if ((marker == 0x22 || marker == 0x23) && fits(table, at, 1, (uint64_t)size)) {
            uint64_t bits = number_at(bytes + at, size);
            uint32_t half = (uint32_t)bits;
            float small;
            double large;
            memcpy(&small, &half, sizeof small);
            memcpy(&large, &bits, sizeof large);
            return size == 4 ? [[NSNumber alloc] initWithFloat:small] : [[NSNumber alloc] initWithDouble:large];
        }
        break;
    case 3:
        if (marker == 0x33 && fits(table, at, 1, 8)) {
            uint64_t bits = number_at(bytes + at, 8);
            double seconds;
            memcpy(&seconds, &bits, sizeof seconds);
            return TqListDate(seconds);
        }
        break;
    case 4:
        if (read_count(table, marker, &at, &count) && fits(table, at, count, 1))
            return TqListData(reader, bytes + at, (CFIndex)count);
        break;
    case 5:
        if (read_count(table, marker, &at, &count) && fits(table, at, count, 1))
            return TqListString(reader, bytes + at, (CFIndex)count, kCFStringEncodingASCII);
        break;
    case 6:
        if (read_count(table, marker, &at, &count) && fits(table, at, count, 2))
            return TqListString(reader, bytes + at, (CFIndex)count * 2, kCFStringEncodingUTF16BE);
        break;
    case 8: {
        int length = (marker & 15) + 1;
        if (length <= 8 && fits(table, at, 1, (uint64_t)length)) {
            uint64_t value = number_at(bytes + at, length);
            if (value <= UINT32_MAX)
                return TqArchiveReferenceMake((uint32_t)value);
        }
        break;
    }
    }
    return TqListFail(reader, "a damaged object at byte %llu", (unsigned long long)at);
}

static id read_reference(Table *table, uint64_t at) {
    return read_object(table, number_at(table->reader->bytes + at, table->reference_size));
}

static id read_container(Table *table, uint8_t marker, uint64_t at) {
    TqListReader *reader = table->reader;
    uint64_t count, size = (uint64_t)table->reference_size;
    bool pairs = marker >> 4 == 0xD;
    if (++table->containers > MostContainers)
        return TqListFail(reader, "too many containers");
    if (!read_count(table, marker, &at, &count) || !fits(table, at, count, pairs ? size * 2 : size))
        return TqListFail(reader, "a container is longer than the data");
    if (!pairs) {
        NSMutableArray *array = [[NSMutableArray alloc] initWithCapacity:(NSUInteger)count];
        for (uint64_t i = 0; i < count; i++) {
            id value = read_reference(table, at + i * size);
            if (!value) {
                [array release];
                return nil;
            }
            [array addObject:value];
            [value release];
        }
        return TqListArray(reader, array);
    }
    NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] initWithCapacity:(NSUInteger)count];
    for (uint64_t i = 0; i < count; i++) {
        id key = read_reference(table, at + i * size), value = nil;
        if (key && ![key isKindOfClass:[NSString class]])
            TqListFail(reader, "a key that is no string");
        else if (key)
            value = read_reference(table, at + (count + i) * size);
        if (value)
            [dictionary setObject:value forKey:key];
        [key release];
        [value release];
        if (!value) {
            [dictionary release];
            return nil;
        }
    }
    return TqListDictionary(reader, dictionary);
}

static id read_object(Table *table, uint64_t index) {
    TqListReader *reader = table->reader;
    if (index >= table->count)
        return TqListFail(reader, "a reference past the last object");
    if (table->made[index])
        return [table->made[index] retain];
    uint64_t at = number_at(table->offsets + index * (uint64_t)table->offset_size, table->offset_size);
    if (at < 8 || at >= table->length)
        return TqListFail(reader, "an offset outside the objects");
    uint8_t marker = reader->bytes[at++];
    id object;
    bool container = marker >> 4 == 0xA || marker >> 4 == 0xD;
    if (container) {
        uint8_t bit = (uint8_t)(1 << (index & 7)), *open = table->open + index / 8;
        if (*open & bit)
            return TqListFail(reader, "a container inside itself");
        if (++reader->depth > TqDeepest)
            return TqListFail(reader, "containers in more than %d others", TqDeepest);
        *open |= bit;
        object = read_container(table, marker, at);
        *open &= (uint8_t)~bit;
        reader->depth--;
    } else {
        object = read_leaf(table, marker, at);
    }
    CFOptionFlags leaves = kCFPropertyListMutableContainersAndLeaves, containers = leaves | kCFPropertyListMutableContainers;
    if (object && !(reader->options & (container ? containers : leaves)))
        table->made[index] = [object retain];
    return object;
}

id TqListReadBinary(TqListReader *reader) {
    uint64_t length = (uint64_t)(reader->end - reader->bytes);
    if (length < 8 + 1 + 1 + 32)
        return TqListFail(reader, "the data ends in the middle of the list");
    const uint8_t *trailer = reader->end - 32;
    Table table = {.reader = reader, .offset_size = trailer[6], .reference_size = trailer[7]};
    table.count = number_at(trailer + 8, 8);
    uint64_t top = number_at(trailer + 16, 8);
    table.length = number_at(trailer + 24, 8);
    if (table.offset_size < 1 || table.offset_size > 8 || table.reference_size < 1 || table.reference_size > 8 || table.length < 9 ||
        table.length > length - 32 || table.count == 0 || table.count > (length - 32 - table.length) / (uint64_t)table.offset_size || top >= table.count)
        return TqListFail(reader, "the last 32 bytes are damaged");
    table.offsets = reader->bytes + table.length;
    table.made = calloc((size_t)table.count, sizeof *table.made);
    table.open = calloc((size_t)table.count / 8 + 1, 1);
    if (!table.made || !table.open)
        TqFail("no memory for a property list");
    id list = read_object(&table, top);
    for (uint64_t i = 0; i < table.count; i++)
        [table.made[i] release];
    free(table.made);
    free(table.open);
    return list;
}

/* ---- Writing */

typedef struct {
    NSMutableArray *objects;  /* in the order of their numbers */
    NSMutableArray *numbers;  /* for a container the numbers of what it holds, as data; for others an empty data */
    NSMutableDictionary *leaves[5]; /* the number of each leaf, one table for each type of equality */
} Writer;

static uint64_t add_object(Writer *writer, id object) {
    int kind = [object isKindOfClass:[NSString class]] ? 0 : [object isKindOfClass:[NSData class]] ? 1 : [object isKindOfClass:[NSDate class]] ? 2
             : [object isKindOfClass:[NSNumber class]] ? ((CFTypeRef)object == kCFBooleanTrue || (CFTypeRef)object == kCFBooleanFalse ? 5
                                                          : CFNumberIsFloatType((CFNumberRef)object) ? 3 : 4) : -1;
    if (kind >= 0 && kind < 5) {
        NSNumber *known = [writer->leaves[kind] objectForKey:object];
        if (known)
            return [known unsignedLongLongValue];
    }
    uint64_t number = [writer->objects count];
    [writer->objects addObject:object];
    if (kind >= 0 && kind < 5)
        [writer->leaves[kind] setObject:@((unsigned long long)number) forKey:object];
    if (kind == 5) { /* the two truths by identity */
        for (uint64_t i = 0; i < number; i++)
            if ([writer->objects objectAtIndex:(NSUInteger)i] == object) {
                [writer->objects removeLastObject];
                return i;
            }
    }
    NSMutableData *held = [NSMutableData data];
    [writer->numbers addObject:held];
    if ([object isKindOfClass:[NSArray class]]) {
        for (id each in object) {
            uint64_t one = add_object(writer, each);
            [held appendBytes:&one length:sizeof one];
        }
    } else if ([object isKindOfClass:[NSDictionary class]]) {
        NSArray *keys = [[object allKeys] sortedArrayUsingFunction:TqListKeyOrder context:NULL];
        for (int values = 0; values < 2; values++)
            for (id key in keys) {
                uint64_t one = add_object(writer, values ? [object objectForKey:key] : key);
                [held appendBytes:&one length:sizeof one];
            }
    }
    return number;
}

static void put_number(NSMutableData *data, uint64_t value, int size) {
    uint8_t bytes[8];
    for (int i = 0; i < size; i++)
        bytes[i] = (uint8_t)(value >> (8 * (size - 1 - i)));
    [data appendBytes:bytes length:(NSUInteger)size];
}
static int bytes_for(uint64_t value) { return value < 1 << 8 ? 1 : value < 1 << 16 ? 2 : value < 1ULL << 32 ? 4 : 8; }
static void put_integer(NSMutableData *data, uint64_t value) {
    int size = bytes_for(value);
    put_number(data, (uint64_t)(0x10 | __builtin_ctz((unsigned)size)), 1);
    put_number(data, value, size);
}
static void put_marker(NSMutableData *data, int kind, uint64_t count) {
    put_number(data, (uint64_t)kind << 4 | (count < 15 ? count : 15), 1);
    if (count >= 15)
        put_integer(data, count);
}

static void put_leaf(NSMutableData *data, id object) {
    uint32_t reference;
    if ([object isKindOfClass:[NSString class]]) {
        CFStringRef string = (CFStringRef)object;
        CFIndex length = CFStringGetLength(string), size = 0;
        CFRange all = CFRangeMake(0, length);
        bool plain = CFStringGetBytes(string, all, kCFStringEncodingASCII, 0, false, NULL, 0, &size) == length;
        put_marker(data, plain ? 5 : 6, (uint64_t)length);
        NSUInteger at = [data length];
        [data increaseLengthBy:(NSUInteger)(plain ? length : length * 2)];
        uint8_t *room = (uint8_t *)[data mutableBytes] + at;
        if (plain) {
            CFStringGetBytes(string, all, kCFStringEncodingASCII, 0, false, room, length, NULL);
        } else {
            for (CFIndex i = 0; i < length; i++) { /* half a pair is written too */
                UniChar c = CFStringGetCharacterAtIndex(string, i);
                room[i * 2] = (uint8_t)(c >> 8);
                room[i * 2 + 1] = (uint8_t)c;
            }
        }
    } else if ([object isKindOfClass:[NSData class]]) {
        put_marker(data, 4, [object length]);
        [data appendData:object];
    } else if ([object isKindOfClass:[NSDate class]]) {
        double seconds = [object timeIntervalSinceReferenceDate];
        uint64_t bits;
        memcpy(&bits, &seconds, sizeof bits);
        put_number(data, 0x33, 1);
        put_number(data, bits, 8);
    } else if (TqArchiveReferenceIs(object, &reference)) {
        int size = bytes_for(reference);
        put_number(data, (uint64_t)(0x80 | (size - 1)), 1);
        put_number(data, reference, size);
    } else if ((CFTypeRef)object == kCFBooleanTrue || (CFTypeRef)object == kCFBooleanFalse) {
        put_number(data, (CFTypeRef)object == kCFBooleanTrue ? 9 : 8, 1);
    } else if (CFNumberIsFloatType((CFNumberRef)object)) {
        double large = [object doubleValue];
        bool is_small = *[object objCType] == 'f' && __builtin_isfinite(large);
        float small = (float)large;
        uint64_t bits;
        uint32_t half;
        memcpy(&bits, &large, sizeof bits);
        memcpy(&half, &small, sizeof half);
        put_number(data, is_small ? 0x22 : 0x23, 1);
        put_number(data, is_small ? half : bits, is_small ? 4 : 8);
    } else {
        long long value = [object longLongValue];
        if (value < 0 && [object compare:@0] == NSOrderedDescending) { /* past the greatest with a sign */
            put_number(data, 0x14, 1);
            put_number(data, 0, 8);
            put_number(data, [object unsignedLongLongValue], 8);
        } else {
            put_integer(data, (uint64_t)value);
        }
    }
}

NSData *TqListWriteBinary(id list) {
    Writer writer = {.objects = [NSMutableArray array], .numbers = [NSMutableArray array]};
    for (int i = 0; i < 5; i++)
        writer.leaves[i] = [NSMutableDictionary dictionary];
    add_object(&writer, list);
    uint64_t count = [writer.objects count];
    int size = bytes_for(count);
    NSMutableData *data = [NSMutableData dataWithBytes:"bplist00" length:8];
    NSMutableData *offsets = [NSMutableData data];
    for (uint64_t i = 0; i < count; i++) {
        uint64_t at = [data length];
        [offsets appendBytes:&at length:sizeof at];
        id object = [writer.objects objectAtIndex:(NSUInteger)i];
        NSData *held = [writer.numbers objectAtIndex:(NSUInteger)i];
        bool pairs = [object isKindOfClass:[NSDictionary class]];
        if (!pairs && ![object isKindOfClass:[NSArray class]]) {
            put_leaf(data, object);
            continue;
        }
        const uint64_t *numbers = [held bytes];
        uint64_t references = [held length] / sizeof *numbers;
        put_marker(data, pairs ? 0xD : 0xA, pairs ? references / 2 : references);
        for (uint64_t j = 0; j < references; j++)
            put_number(data, numbers[j], size);
    }
    uint64_t end = [data length];
    int offset_size = bytes_for(end);
    const uint64_t *each = [offsets bytes];
    for (uint64_t i = 0; i < count; i++)
        put_number(data, each[i], offset_size);
    put_number(data, 0, 6);
    put_number(data, (uint64_t)offset_size, 1);
    put_number(data, (uint64_t)size, 1);
    put_number(data, count, 8);
    put_number(data, 0, 8);
    put_number(data, end, 8);
    return data;
}
