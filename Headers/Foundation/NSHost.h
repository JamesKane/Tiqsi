/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSHOST_H
#define FOUNDATION_NSHOST_H

#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSString;

TQ_PUBLIC_CLASS
@interface NSHost : NSObject {
@private
    NSString *_tq_asked;
    NSArray *_tq_names, *_tq_addresses;
    int _tq_kind;
}
+ (instancetype)currentHost;
+ (instancetype)hostWithName:(NSString *)name;
+ (instancetype)hostWithAddress:(NSString *)address;
- (BOOL)isEqualToHost:(NSHost *)aHost;
/* These may ask the network, once. */
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSArray<NSString *> *names;
@property (readonly, copy) NSString *address;
@property (readonly, copy) NSArray<NSString *> *addresses;
@property (readonly, copy) NSString *localizedName;
@end

#endif
