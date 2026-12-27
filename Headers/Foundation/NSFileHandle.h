/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSFILEHANDLE_H
#define FOUNDATION_NSFILEHANDLE_H

#import <Foundation/NSException.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSData, NSError, NSString, NSURL;

FOUNDATION_EXPORT NSExceptionName const NSFileHandleOperationException;
FOUNDATION_EXPORT NSNotificationName const NSFileHandleReadCompletionNotification;
FOUNDATION_EXPORT NSNotificationName const NSFileHandleReadToEndOfFileCompletionNotification;
FOUNDATION_EXPORT NSNotificationName const NSFileHandleConnectionAcceptedNotification;
FOUNDATION_EXPORT NSNotificationName const NSFileHandleDataAvailableNotification;
FOUNDATION_EXPORT NSString *const NSFileHandleNotificationDataItem;
FOUNDATION_EXPORT NSString *const NSFileHandleNotificationFileHandleItem;
FOUNDATION_EXPORT NSString *const NSFileHandleNotificationMonitorModes;

TQ_PUBLIC_CLASS
@interface NSFileHandle : NSObject {
  @private
    void *_tq_handle;
}
- (instancetype)initWithFileDescriptor:(int)fd closeOnDealloc:(BOOL)closeopt;
@property (readonly) int fileDescriptor;
@property (readonly, copy) NSData *availableData;
- (NSData *)readDataToEndOfFileAndReturnError:(NSError **)error;
- (NSData *)readDataUpToLength:(NSUInteger)length error:(NSError **)error;
- (BOOL)writeData:(NSData *)data error:(NSError **)error;
- (BOOL)getOffset:(unsigned long long *)offsetInFile error:(NSError **)error;
- (BOOL)seekToEndReturningOffset:(unsigned long long *)offsetInFile error:(NSError **)error;
- (BOOL)seekToOffset:(unsigned long long)offset error:(NSError **)error;
- (BOOL)truncateAtOffset:(unsigned long long)offset error:(NSError **)error;
- (BOOL)synchronizeAndReturnError:(NSError **)error;
- (BOOL)closeAndReturnError:(NSError **)error;
@end

/* These raise NSFileHandleOperationException. */
@interface NSFileHandle (NSFileHandleRaising)
- (NSData *)readDataToEndOfFile;
- (NSData *)readDataOfLength:(NSUInteger)length;
- (void)writeData:(NSData *)data;
@property (readonly) unsigned long long offsetInFile;
- (unsigned long long)seekToEndOfFile;
- (void)seekToFileOffset:(unsigned long long)offset;
- (void)truncateFileAtOffset:(unsigned long long)offset;
- (void)synchronizeFile;
- (void)closeFile;
@end

@interface NSFileHandle (NSFileHandleCreation)
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardInput;
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardOutput;
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardError;
@property (class, readonly, strong) NSFileHandle *fileHandleWithNullDevice;
+ (instancetype)fileHandleForReadingAtPath:(NSString *)path;
+ (instancetype)fileHandleForWritingAtPath:(NSString *)path;
+ (instancetype)fileHandleForUpdatingAtPath:(NSString *)path;
+ (instancetype)fileHandleForReadingFromURL:(NSURL *)url error:(NSError **)error;
+ (instancetype)fileHandleForWritingToURL:(NSURL *)url error:(NSError **)error;
+ (instancetype)fileHandleForUpdatingURL:(NSURL *)url error:(NSError **)error;
- (instancetype)initWithFileDescriptor:(int)fd;
@end

@interface NSFileHandle (NSFileHandleAsynchronousAccess)
- (void)readInBackgroundAndNotifyForModes:(NSArray<NSString *> *)modes;
- (void)readInBackgroundAndNotify;
- (void)readToEndOfFileInBackgroundAndNotifyForModes:(NSArray<NSString *> *)modes;
- (void)readToEndOfFileInBackgroundAndNotify;
- (void)acceptConnectionInBackgroundAndNotifyForModes:(NSArray<NSString *> *)modes;
- (void)acceptConnectionInBackgroundAndNotify;
- (void)waitForDataInBackgroundAndNotifyForModes:(NSArray<NSString *> *)modes;
- (void)waitForDataInBackgroundAndNotify;
@property (copy) void (^readabilityHandler)(NSFileHandle *);
@property (copy) void (^writeabilityHandler)(NSFileHandle *);
@end

TQ_PUBLIC_CLASS
@interface NSPipe : NSObject {
  @private
    NSFileHandle *_tq_reading, *_tq_writing;
}
@property (readonly, retain) NSFileHandle *fileHandleForReading;
@property (readonly, retain) NSFileHandle *fileHandleForWriting;
+ (NSPipe *)pipe;
@end

#endif
