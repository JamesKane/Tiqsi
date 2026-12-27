/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/kit-interface.md §5 */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "kit.h"
#include <CoreFoundation/CFMessagePort.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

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

/* ---- Message ports, from outside (docs/lld/local-ports.md §2, §3) */

static int raw_socket(const char *path, bool listens) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    strncpy(address.sun_path, path, sizeof address.sun_path - 1);
    int descriptor = socket(AF_UNIX, SOCK_STREAM, 0);
    if (listens ? !bind(descriptor, (struct sockaddr *)&address, sizeof address) : !connect(descriptor, (struct sockaddr *)&address, sizeof address))
        return descriptor;
    close(descriptor);
    return -1;
}
/* Whether the port ends a connection that sends this. */
static bool ends_after(const char *path, const void *bytes, size_t length) {
    int descriptor = raw_socket(path, false);
    char byte;
    struct pollfd asked = {.fd = descriptor, .events = POLLIN};
    bool ended = descriptor >= 0 && write(descriptor, bytes, length) == (ssize_t)length && poll(&asked, 1, 500) == 1 && read(descriptor, &byte, 1) <= 0;
    close(descriptor);
    return ended;
}
static CFDataRef no_answer(CFMessagePortRef port, SInt32 number, CFDataRef data, void *info) {
    (void)port, (void)number, (void)data, (void)info;
    return NULL;
}

TEST(message_port_files, "CFMessagePortCreateLocal") {
    NSFileManager *files = [NSFileManager defaultManager];
    char runtime[256], folder[300], path[400] = "";
    snprintf(runtime, sizeof runtime, "%s/tqXXXXXX", [[NSTemporaryDirectory() stringByStandardizingPath] fileSystemRepresentation]);
    EXPECT(mkdtemp(runtime) != NULL);
    setenv("XDG_RUNTIME_DIR", runtime, 1);
    snprintf(folder, sizeof folder, "%s/tiqsi-ports", runtime);
    CFMessagePortRef port = CFMessagePortCreateLocal(NULL, CFSTR("tqt"), no_answer, NULL, NULL);
    EXPECT(port != NULL);
    struct stat about;
    EXPECT(!stat(folder, &about) && (about.st_mode & 0777) == 0700);
    NSArray *inside = [files contentsOfDirectoryAtPath:[NSString stringWithUTF8String:folder] error:NULL];
    EXPECT_UINT([inside count], 2);
    for (NSString *each in inside)
        if (![each hasSuffix:@".lock"])
            snprintf(path, sizeof path, "%s/%s", folder, [each UTF8String]);

    uint8_t junk[24] = "nothing of ours........", request[24] = {'T', 'q', 'P', '1', 2}, name[27] = {'T', 'q', 'P', '1', 1}, large[24] = {'T', 'q', 'P', '1', 1};
    name[16] = 3;
    memcpy(name + 24, "abc", 3); /* another name */
    large[19] = 0x7F;
    EXPECT(ends_after(path, junk, 24) && ends_after(path, request, 24) && ends_after(path, name, 27) && ends_after(path, large, 24));
    EXPECT(CFMessagePortIsValid(port));

    CFMessagePortInvalidate(port);
    CFRelease(port);
    EXPECT_UINT([[files contentsOfDirectoryAtPath:[NSString stringWithUTF8String:folder] error:NULL] count], 0);

    /* What a process leaves that died: a socket that nobody listens to. */
    close(raw_socket(path, true));
    EXPECT(CFMessagePortCreateRemote(NULL, CFSTR("tqt")) == NULL);
    port = CFMessagePortCreateLocal(NULL, CFSTR("tqt"), no_answer, NULL, NULL);
    CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, CFSTR("tqt"));
    EXPECT(port && remote);
    if (port)
        CFMessagePortInvalidate(port);

    chmod(folder, 0755); /* open to others */
    EXPECT(CFMessagePortCreateLocal(NULL, CFSTR("tqt"), no_answer, NULL, NULL) == NULL);
    unsetenv("XDG_RUNTIME_DIR");
    [files removeItemAtPath:[NSString stringWithUTF8String:runtime] error:NULL];
}
