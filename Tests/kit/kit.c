/* SPDX-License-Identifier: BSD-2-Clause */
#include "kit.h"

#include <string.h>

int pictures_ended;

static void end(void *object) {
    Picture *picture = object;
    pictures_ended++;
    if (picture->held)
        CFRelease(picture->held);
}

static Boolean equal(const void *a, const void *b) {
    return ((const Picture *)a)->width == ((const Picture *)b)->width;
}

static CFHashCode hash(const void *object) {
    return (CFHashCode)((const Picture *)object)->width;
}

/* The tests run on one thread, so a plain check is enough here. */
#define TYPE(function, ...)                                                                         \
    CFTypeID function(void) {                                                                       \
        static const TqKitType type = {__VA_ARGS__};                                                \
        static CFTypeID made;                                                                       \
        return made ? made : (made = TqKitRegister(&type));                                         \
    }

TYPE(PictureGetTypeID, .size = sizeof(TqKitType), .name = "TqtPicture", .instance_size = sizeof(Picture),
     .finalize = end, .equal = equal, .hash = hash)
TYPE(GlyphGetTypeID, .size = sizeof(TqKitType), .name = "TqtGlyph", .instance_size = sizeof(Picture),
     .finalize = end, .equal = equal, .hash = hash, .face = "TqtGlyphFace")
TYPE(LostGetTypeID, .size = sizeof(TqKitType), .name = "TqtLost", .instance_size = sizeof(Picture),
     .face = "TqtNoSuchClass")
/* What lies beyond its size is not read. */
TYPE(OldGetTypeID, .size = offsetof(TqKitType, equal), .name = "TqtOld", .instance_size = sizeof(Picture),
     .equal = (Boolean (*)(const void *, const void *))1)

Picture *PictureCreate(CFAllocatorRef allocator, int width, CFTypeRef held) {
    Picture *picture = TqKitCreate(allocator, PictureGetTypeID(), (size_t)width);
    if (picture) {
        picture->width = width;
        picture->held = held ? CFRetain(held) : NULL;
        memset(picture->pixels, 0xFF, (size_t)width);
    }
    return picture;
}
