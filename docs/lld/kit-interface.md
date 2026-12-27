<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The interface for kits

Status: built

The C interface by which `CoreGraphics`, `CoreText` and other kits define CoreFoundation types. Details
[libraries §9](../designs/libraries.md); serves [binary interface §6](../requirements/binary-interface.md). It is public and
held to [binary interface §7](../requirements/binary-interface.md) from the first release. The code is `TqKit.m`. `copy_description` is
kept and not yet called (M3).

## 1. The header

`Headers/Kit/TiqsiKit.h`. It includes `CoreFoundation/CFBase.h` and nothing of Objective-C, and compiles as C and C++.
Swift's importer is not tried.

```c
typedef struct {
    void *isa;
    uint64_t info;
} TqKitObject;                      /* a kit's structure begins with this, and does not touch it */

typedef struct {
    uint32_t size;                  /* sizeof(TqKitType): what the kit was compiled with */
    uint32_t flags;                 /* 0 */
    const char *name;               /* "CGImage" */
    size_t instance_size;           /* the kit's whole structure, TqKitObject included */
    void (*finalize)(void *object);                       /* or NULL */
    Boolean (*equal)(const void *a, const void *b);       /* NULL: only itself */
    CFHashCode (*hash)(const void *object);               /* NULL: from its address */
    CFStringRef (*copy_description)(const void *object);  /* NULL: the name and address */
    const char *face;                                     /* an Objective-C class's name, or NULL */
} TqKitType;

CF_EXPORT CFTypeID TqKitRegister(const TqKitType *type);
CF_EXPORT void *TqKitCreate(CFAllocatorRef allocator, CFTypeID type, size_t extra);
```

- `TqKitRegister` copies the structure, and the strings' addresses with it: they are constants of the kit. It answers the new
  type, or 0 and a message for a wrong one: no name, an `instance_size` below that of `TqKitObject`, or a name registered twice.
- `TqKitCreate` gives zeroed memory with a count of one, and `extra` bytes after the kit's structure.
- **A field is added at the end of `TqKitType` only.** `size` says which fields a kit knows, and a field that it does not know is
  taken as 0.

The names begin with `TqKit` and are not Apple's: Apple's functions of this kind are private to it, and no program imports
them.

## 2. How a kit uses it

```c
struct CGThing { TqKitObject base; int width; };

CFTypeID CGThingGetTypeID(void) {
    static dispatch_once_t once; static CFTypeID type;
    dispatch_once_f(&once, &type, register_thing);
    return type;
}
```

`CFRetain`, `CFRelease`, `CFEqual`, `CFHash`, `CFGetTypeID`, weak references and collections then work on it, and so do
`retain` and the rest from Objective-C.

**A Swift kit** holds its Swift object as a reference in a field, and releases it in `finalize`; or keeps its fields in the C
structure ([binary interface §10](../requirements/binary-interface.md) item 4). Both are uses of §1, and need nothing more.

## 3. Behind it

- **A type without a face is an instance of one class of ours for all of them,** `TqKitInstance`. Its methods find the type in
  `info` ([instances §1](instances.md)) and call its functions. So registering makes no class.
- **A type with a face** gets a class made while running, `TqKit_` and the type's name, a subclass of the face with the
  same methods. So an instance is an `NSFont`, and has `NSFont`'s methods.
- The table of types grows by blocks that never move, so it is read without a lock. A type is written before its number is
  given out.
- `isEqual:` calls `equal` only for two objects of one type. `hash` and `equal` are the kit's to keep in agreement.
- `finalize` runs from `dealloc`, while the structure is whole. It releases what the fields hold, and not the object.

## 4. The face

1. **It is looked up when the first instance is made,** and not at the registration, since the kit that has the class may load
   later.
2. **If the class is not there then, the type has no face, for good:** the instances are of `TqKitInstance`. A process that
   links AppKit has all its classes before any code runs. One that loads AppKit later, after it has made a `CTFont`, has fonts
   that are no `NSFont`. Changing the class of objects that exist is not safe while other threads use them.
3. **The face, and each class above it, declares no field.** Otherwise the kit's structure would lie over the field. It is
   checked at the lookup, by the size of an instance; a wrong one ends the process with a message that names the class.
4. A method of the face reaches the kit's structure by a cast of `self`, or by the kit's functions.
5. `alloc` on the face is the face's own affair. AppKit's `NSFont` gives objects that `CoreText` made.

## 5. Tests

A kit in C is compiled into the test executable, `Tests/kit/`. It includes `TiqsiKit.h`, which Apple's Foundation has not. So
these tests have no oracle, as [oracle §1](../requirements/oracle.md) allows for this subject alone. The build leaves the
folder out of `oracle`, and the runner asks for no admission of its cases. What a program sees of a kit's object is stated first with a type of
Apple's in `oracle`, in `Tests/objects/`: that any CoreFoundation object is retained, compared, hashed and held weakly from
both sides.

The cases: count from both sides, and `finalize` once; equality and hash by the kit's functions; two types that are never
equal; a face, its methods, and `isKindOfClass:`; a face that is absent; a `TqKitType` of a smaller `size`; `extra` bytes; a
wrong registration, in a child process.

## 6. Open items

1. Whether `CoreGraphics` of Otorongo works on this is shown by trying it, once M2 is built.

## 7. A server's certificates

For the personality's `Security`, whose `SecTrust` stands on what a delegate of `NSURLSession` is shown ([url-session §5](url-session.md)). `serverTrust` of a protection space is an object of a kit's type named
`TqServerTrust`:

```c
CF_EXPORT CFArrayRef TqServerTrustCopyCertificates(CFTypeRef trust);  /* CFData in DER, the server's own first */
CF_EXPORT CFStringRef TqServerTrustCopyHost(CFTypeRef trust);         /* the name that was connected to */
```
