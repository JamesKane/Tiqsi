/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSTASK_H
#define FOUNDATION_NSTASK_H

#import <Foundation/NSNotification.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSThread.h>

@class NSArray<ObjectType>, NSDictionary<KeyType, ObjectType>, NSError, NSString, NSURL;

typedef NS_ENUM(NSInteger, NSTaskTerminationReason) {
    NSTaskTerminationReasonExit = 1,
    NSTaskTerminationReasonUncaughtSignal = 2
};

TQ_PUBLIC_CLASS
@interface NSTask : NSObject {
@private
    void *_tq_task;
}
- (instancetype)init;
@property (copy) NSURL *executableURL;
@property (copy) NSArray<NSString *> *arguments;
@property (copy) NSDictionary<NSString *, NSString *> *environment;
@property (copy) NSURL *currentDirectoryURL;
/* Each an NSFileHandle or an NSPipe. */
@property (retain) id standardInput;
@property (retain) id standardOutput;
@property (retain) id standardError;
- (BOOL)launchAndReturnError:(NSError **)error;
- (void)interrupt;
- (void)terminate;
- (BOOL)suspend;
- (BOOL)resume;
@property (readonly) int processIdentifier;
@property (readonly, getter=isRunning) BOOL running;
@property (readonly) int terminationStatus;
@property (readonly) NSTaskTerminationReason terminationReason;
@property (copy) void (^terminationHandler)(NSTask *);
@property NSQualityOfService qualityOfService;
@end

@interface NSTask (NSTaskConveniences)
+ (NSTask *)launchedTaskWithExecutableURL:(NSURL *)url arguments:(NSArray<NSString *> *)arguments error:(NSError **)error
                       terminationHandler:(void (^)(NSTask *))terminationHandler;
- (void)waitUntilExit;
@end

@interface NSTask (NSDeprecated)
@property (copy) NSString *launchPath;
@property (copy) NSString *currentDirectoryPath;
- (void)launch;
+ (NSTask *)launchedTaskWithLaunchPath:(NSString *)path arguments:(NSArray<NSString *> *)arguments;
@end

FOUNDATION_EXPORT NSNotificationName const NSTaskDidTerminateNotification;

#endif
