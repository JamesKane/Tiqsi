/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSNULL_H
#define FOUNDATION_NSNULL_H

#import <Foundation/NSObject.h>

TQ_PUBLIC_CLASS
@interface NSNull : NSObject <NSCopying>
+ (NSNull *)null;
@end

@interface NSNull (NSCoding) <NSSecureCoding>
@end

#endif
