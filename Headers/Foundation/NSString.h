/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSSTRING_H
#define FOUNDATION_NSSTRING_H

#import <Foundation/NSObject.h>

typedef unsigned short unichar;

TQ_PUBLIC_CLASS
@interface NSString : NSObject <NSCopying>
@property (readonly) NSUInteger length;
- (unichar)characterAtIndex:(NSUInteger)index;
@end

#endif
