/* SPDX-License-Identifier: BSD-2-Clause */
/* What Tests/bundles loads. */
#include <objc/objc.h>
#include <stddef.h>

__attribute__((objc_root_class))
@interface TqtPlug {
    Class isa;
}
+ (int)number;
@end
@implementation TqtPlug
+ (int)number { return 41; }
@end

int tqt_number(void);
int tqt_number(void) { return 42; }
int tqt_data = 7;

/* A factory of CFPlugIn's: it answers with its own argument. */
void *tqt_factory(void *allocator, const void *type);
void *tqt_factory(void *allocator, const void *type) {
    (void)allocator;
    return (void *)type;
}
