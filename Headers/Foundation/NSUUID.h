/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSUUID_H
#define FOUNDATION_NSUUID_H

#ifdef __APPLE__
#include <uuid/uuid.h>
#else
#define _UUID_T
typedef unsigned char uuid_t[16];
#endif

#import <Foundation/NSObject.h>

@class NSString;

TQ_PUBLIC_CLASS
@interface NSUUID : NSObject <NSCopying>
+ (instancetype)UUID;
- (instancetype)init;
- (instancetype)initWithUUIDString:(NSString *)string;
- (instancetype)initWithUUIDBytes:(const uuid_t)bytes;
- (void)getUUIDBytes:(uuid_t)uuid;
- (NSComparisonResult)compare:(NSUUID *)otherUUID;
@property (readonly, copy) NSString *UUIDString;
@end

@interface NSUUID (NSCoding) <NSSecureCoding>
@end

#endif
