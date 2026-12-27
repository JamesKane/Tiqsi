/* SPDX-License-Identifier: BSD-2-Clause */
/* A kit, written in C as CoreGraphics would be. */
#ifndef KIT_H
#define KIT_H

#include <Kit/TiqsiKit.h>

typedef struct {
    TqKitObject base;
    int width;
    CFTypeRef held;
    unsigned char pixels[];
} Picture;

extern int pictures_ended;

CFTypeID PictureGetTypeID(void);
Picture *PictureCreate(CFAllocatorRef allocator, int width, CFTypeRef held);

/* Types with a face: one whose class is there, and one whose class is not. */
CFTypeID GlyphGetTypeID(void);
CFTypeID LostGetTypeID(void);

/* A kit that knows only the fields up to finalize. */
CFTypeID OldGetTypeID(void);

#endif
