/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/kit-interface.md §5 */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

#include "kit.h"

@interface TqtGlyphFace : NSObject
@property (readonly) int width;
@end

@implementation TqtGlyphFace
- (int)width { return ((Picture *)self)->width; }
@end

extern id objc_initWeak(id *location, id object);
extern id objc_loadWeak(id *location);
extern void objc_destroyWeak(id *location);

TEST(counted_from_both_sides, "TqKitCreate") {
    pictures_ended = 0;
    Picture *picture = PictureCreate(NULL, 3, NULL);
    [(id)picture retain];
    CFRelease(picture);
    CFRetain(picture);
    [(id)picture release];
    id weak;
    objc_initWeak(&weak, (id)picture);
    @autoreleasepool { EXPECT_PTR(objc_loadWeak(&weak), picture); }
    EXPECT_INT(pictures_ended, 0);
    CFRelease(picture);
    EXPECT_INT(pictures_ended, 1);
    EXPECT_PTR(objc_loadWeak(&weak), NULL);
    objc_destroyWeak(&weak);
}

TEST(type, "CFGetTypeID") {
    Picture *picture = PictureCreate(NULL, 3, NULL);
    EXPECT(PictureGetTypeID() != 0);
    EXPECT_UINT(CFGetTypeID(picture), PictureGetTypeID());
    EXPECT(PictureGetTypeID() != GlyphGetTypeID());
    CFRelease(picture);
}

TEST(memory_is_zeroed, "TqKitCreate") {
    Picture *picture = TqKitCreate(NULL, PictureGetTypeID(), 100);
    EXPECT_INT(picture->width, 0);
    EXPECT_PTR(picture->held, NULL);
    for (int i = 0; i < 100; i++)
        EXPECT_INT(picture->pixels[i], 0);
    CFRelease(picture);
}

TEST(equality, "CFEqual") {
    Picture *a = PictureCreate(NULL, 3, NULL), *b = PictureCreate(NULL, 3, NULL), *c = PictureCreate(NULL, 4, NULL);
    EXPECT(CFEqual(a, b));
    EXPECT(!CFEqual(a, c));
    EXPECT([(id)a isEqual:(id)b]);
    EXPECT_UINT(CFHash(a), 3);
    Picture *glyph = TqKitCreate(NULL, GlyphGetTypeID(), 0);
    glyph->width = 3;
    EXPECT(!CFEqual(a, glyph));
    EXPECT(!CFEqual(glyph, a));
    EXPECT(!CFEqual(a, kCFNull));
    CFRelease(a), CFRelease(b), CFRelease(c), CFRelease(glyph);
}

TEST(holds_an_object, "finalize") {
    Picture *inner = PictureCreate(NULL, 1, NULL), *outer = PictureCreate(NULL, 2, inner);
    CFRelease(inner);
    pictures_ended = 0;
    CFRelease(outer);
    EXPECT_INT(pictures_ended, 2);
}

TEST(face, "a kit's type with a face") {
    Picture *glyph = TqKitCreate(NULL, GlyphGetTypeID(), 0), *other = TqKitCreate(NULL, GlyphGetTypeID(), 0);
    glyph->width = other->width = 12;
    EXPECT([(id)glyph isKindOfClass:[TqtGlyphFace class]]);
    EXPECT_INT([(TqtGlyphFace *)glyph width], 12);
    EXPECT_UINT(CFGetTypeID(glyph), GlyphGetTypeID());
    EXPECT(CFEqual(glyph, other));
    pictures_ended = 0;
    [(id)glyph release];
    CFRelease(other);
    EXPECT_INT(pictures_ended, 2);
}

TEST(face_that_is_absent, "a kit's type with a face") {
    Picture *lost = TqKitCreate(NULL, LostGetTypeID(), 0);
    EXPECT_UINT(CFGetTypeID(lost), LostGetTypeID());
    EXPECT([(id)lost isKindOfClass:[NSObject class]]);
    CFRelease(lost);
}

TEST(older_kit, "TqKitRegister") {
    Picture *a = TqKitCreate(NULL, OldGetTypeID(), 0), *b = TqKitCreate(NULL, OldGetTypeID(), 0);
    REQUIRE(a && b);
    EXPECT(!CFEqual(a, b));
    EXPECT(CFEqual(a, a));
    CFRelease(a), CFRelease(b);
}

static int allocated, freed;
static void *allocate(CFIndex size, CFOptionFlags hint, void *info) {
    (void)hint, (void)info;
    allocated++;
    return malloc((size_t)size);
}
static void deallocate(void *memory, void *info) {
    (void)info;
    freed++;
    free(memory);
}

TEST(allocator, "TqKitCreate") {
    CFAllocatorContext context = {.allocate = allocate, .deallocate = deallocate};
    CFAllocatorRef allocator = CFAllocatorCreate(NULL, &context);
    pictures_ended = 0;
    Picture *picture = PictureCreate(allocator, 5, NULL);
    CFRelease(allocator);
    EXPECT_INT(picture->pixels[4], 0xFF);
    CFRelease(picture);
    EXPECT_INT(pictures_ended, 1);
    EXPECT_INT(allocated, freed);
}

/* Each is refused with a message, so this is in a process of its own. */
CHILD(registers_wrongly) {
    (void)argc, (void)argv;
    TqKitType type = {.size = sizeof type, .name = "TqtWrong", .instance_size = sizeof(TqKitObject)};
    int refused = 0;
    TqKitType wrong = type;
    wrong.size = 8;
    refused += TqKitRegister(&wrong) == 0;
    wrong = type, wrong.name = NULL;
    refused += TqKitRegister(&wrong) == 0;
    wrong = type, wrong.instance_size = 8;
    refused += TqKitRegister(&wrong) == 0;
    EXPECT(TqKitRegister(&type) != 0);
    refused += TqKitRegister(&type) == 0;
    return refused;
}

TEST(wrong_registrations, "TqKitRegister") {
    tq_process child = tq_child("registers_wrongly", NULL);
    EXPECT_INT(tq_finish(&child), 4);
}

/* The kit's fields would lie over it. */
@interface TqtFaceWithAField : NSObject {
    int field;
}
@end
@implementation TqtFaceWithAField
@end

CHILD(has_a_face_with_a_field) {
    (void)argc, (void)argv;
    TqKitType type = {.size = sizeof type, .name = "TqtField", .instance_size = sizeof(TqKitObject),
                      .face = "TqtFaceWithAField"};
    TqKitCreate(NULL, TqKitRegister(&type), 0);
    return 0;
}

TEST(face_with_a_field, "a kit's type with a face") {
    tq_process child = tq_child("has_a_face_with_a_field", NULL);
    EXPECT_INT(tq_finish(&child), -1);
}
