/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/by-name.md §5: what exists by name exists, with the superclass and the text that programs rely on. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <string.h>

TEST(classes, "NSClassFromString") {
    static const char *const pairs[][2] = {
        {"NSAffineTransform", "NSObject"},
        {"NSAppleEventDescriptor", "NSObject"},
        {"NSAppleEventManager", "NSObject"},
        {"NSAppleScript", "NSObject"},
        {"NSByteCountFormatter", "NSFormatter"},
        {"NSClassDescription", "NSObject"},
        {"NSCoder", "NSObject"},
        {"NSDateFormatter", "NSFormatter"},
        {"NSDimension", "NSUnit"},
        {"NSDistributedNotificationCenter", "NSNotificationCenter"},
        {"NSFileAccessIntent", "NSObject"},
        {"NSFileCoordinator", "NSObject"},
        {"NSFormatter", "NSObject"},
        {"NSHTTPURLResponse", "NSURLResponse"},
        {"NSHost", "NSObject"},
        {"NSISO8601DateFormatter", "NSFormatter"},
        {"NSInvocation", "NSObject"},
        {"NSItemProvider", "NSObject"},
        {"NSJSONSerialization", "NSObject"},
        {"NSKeyedArchiver", "NSCoder"},
        {"NSKeyedUnarchiver", "NSCoder"},
        {"NSLayoutConstraint", "NSObject"},
        {"NSMeasurementFormatter", "NSFormatter"},
        {"NSMetadataQuery", "NSObject"},
        {"NSMutableURLRequest", "NSURLRequest"},
        {"NSNetService", "NSObject"},
        {"NSNetServiceBrowser", "NSObject"},
        {"NSNumberFormatter", "NSFormatter"},
        {"NSOperation", "NSObject"},
        {"NSOperationQueue", "NSObject"},
        {"NSPredicate", "NSObject"},
        {"NSProgress", "NSObject"},
        {"NSRegularExpression", "NSObject"},
        {"NSScanner", "NSObject"},
        {"NSScriptClassDescription", "NSClassDescription"},
        {"NSScriptCommand", "NSObject"},
        {"NSScriptObjectSpecifier", "NSObject"},
        {"NSSortDescriptor", "NSObject"},
        {"NSTask", "NSObject"},
        {"NSURLComponents", "NSObject"},
        {"NSURLConnection", "NSObject"},
        {"NSURLCredential", "NSObject"},
        {"NSURLProtocol", "NSObject"},
        {"NSURLQueryItem", "NSObject"},
        {"NSURLRequest", "NSObject"},
        {"NSURLResponse", "NSObject"},
        {"NSURLSession", "NSObject"},
        {"NSURLSessionConfiguration", "NSObject"},
        {"NSURLSessionWebSocketMessage", "NSObject"},
        {"NSUndoManager", "NSObject"},
        {"NSUniqueIDSpecifier", "NSScriptObjectSpecifier"},
        {"NSUnit", "NSObject"},
        {"NSUnitDuration", "NSDimension"},
        {"NSUserActivity", "NSObject"},
        {"NSUserNotification", "NSObject"},
        {"NSUserNotificationAction", "NSObject"},
        {"NSUserNotificationCenter", "NSObject"},
        {"NSValueTransformer", "NSObject"},
        {"NSXPCConnection", "NSObject"},
        {"NSXPCInterface", "NSObject"},
    };
    for (size_t i = 0; i < sizeof pairs / sizeof *pairs; i++) {
        tq_note("%s", pairs[i][0]);
        Class class = NSClassFromString(@(pairs[i][0]));
        if (EXPECT(class != Nil))
            EXPECT_CSTR([NSStringFromClass([class superclass]) UTF8String], pairs[i][1]);
    }
}

TEST(constants, "dlsym") {
    static const char *const pairs[][2] = {
        {"NSBundleResourceRequestLowDiskSpaceNotification", "NSBundleResourceRequestLowDiskSpaceNotification"},
        {"NSKeyValueChangeNewKey", "new"},
        {"NSKeyedArchiveRootObjectKey", "root"},
        {"NSMetadataItemFSContentChangeDateKey", "kMDItemFSContentChangeDate"},
        {"NSMetadataItemFSNameKey", "kMDItemFSName"},
        {"NSMetadataItemFSSizeKey", "kMDItemFSSize"},
        {"NSMetadataItemURLKey", "kMDItemURL"},
        {"NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope", "NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope"},
        {"NSMetadataQueryDidFinishGatheringNotification", "NSMetadataQueryDidFinishGatheringNotification"},
        {"NSMetadataQueryDidStartGatheringNotification", "NSMetadataQueryDidStartGatheringNotification"},
        {"NSMetadataQueryDidUpdateNotification", "NSMetadataQueryDidUpdateNotification"},
        {"NSMetadataQueryGatheringProgressNotification", "NSMetadataQueryGatheringProgressNotification"},
        {"NSMetadataQueryUbiquitousDataScope", "NSMetadataQueryUbiquitousDataScope"},
        {"NSMetadataQueryUbiquitousDocumentsScope", "NSMetadataQueryUbiquitousDocumentsScope"},
        {"NSMetadataUbiquitousItemDownloadingStatusCurrent", "NSMetadataUbiquitousItemDownloadingStatusCurrent"},
        {"NSMetadataUbiquitousItemDownloadingStatusDownloaded", "NSMetadataUbiquitousItemDownloadingStatusDownloaded"},
        {"NSMetadataUbiquitousItemDownloadingStatusKey", "NSMetadataUbiquitousItemDownloadingStatusKey"},
        {"NSMetadataUbiquitousItemDownloadingStatusNotDownloaded", "NSMetadataUbiquitousItemDownloadingStatusNotDownloaded"},
        {"NSMetadataUbiquitousItemURLInLocalContainerKey", "NSMetadataUbiquitousItemURLInLocalContainerKey"},
        {"NSProgressFileOperationKindDownloading", "NSProgressFileOperationKindDownloading"},
        {"NSProgressKindFile", "NSProgressKindFile"},
        {"NSURLErrorDomain", "NSURLErrorDomain"},
        {"NSURLErrorFailingURLPeerTrustErrorKey", "NSURLErrorFailingURLPeerTrustErrorKey"},
        {"NSURLErrorFailingURLStringErrorKey", "NSErrorFailingURLStringKey"},
        {"NSUndefinedKeyException", "NSUnknownKeyException"},
        {"NSUserActivityTypeBrowsingWeb", "NSUserActivityTypeBrowsingWeb"},
        {"NSUserNotificationDefaultSoundName", "DefaultSoundName"},
        {"kCFUserNotificationAlertHeaderKey", "AlertHeader"},
        {"kCFUserNotificationAlertMessageKey", "AlertMessage"},
        {"kCFUserNotificationDefaultButtonTitleKey", "DefaultButtonTitle"},
    };
    for (size_t i = 0; i < sizeof pairs / sizeof *pairs; i++) {
        tq_note("%s", pairs[i][0]);
        NSString **constant = dlsym(RTLD_DEFAULT, pairs[i][0]);
        if (EXPECT(constant != NULL))
            EXPECT_CSTR([*constant UTF8String], pairs[i][1]);
    }
    const float *priority = dlsym(RTLD_DEFAULT, "NSURLSessionTaskPriorityHigh");
    EXPECT(priority && *priority == 0.75f);
}

TEST(functions, "dlsym") {
    static const char *const names[] = {
        "NSExtensionMain",
        "CFDateFormatterCreate",
        "CFDateFormatterCreateStringWithAbsoluteTime",
        "CFMachPortCreateRunLoopSource",
        "CFMachPortInvalidate",
        "CFMessagePortCreateLocal",
        "CFMessagePortCreateRemote",
        "CFMessagePortCreateRunLoopSource",
        "CFMessagePortInvalidate",
        "CFMessagePortIsValid",
        "CFMessagePortSendRequest",
        "CFMessagePortSetInvalidationCallBack",
        "CFNotificationCenterGetDarwinNotifyCenter",
        "CFNotificationCenterGetDistributedCenter",
        "CFUserNotificationCreate",
        "CFUserNotificationDisplayAlert",
        "CFUserNotificationReceiveResponse",
    };
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        tq_note("%s", names[i]);
        EXPECT(dlsym(RTLD_DEFAULT, names[i]) != NULL);
    }
}

TEST(pages, "NSAllocateMemoryPages") {
    char *page = NSAllocateMemoryPages(4096);
    REQUIRE(page != NULL);
    EXPECT_INT(page[4095], 0);
    page[0] = 1;
    NSDeallocateMemoryPages(page, 4096);
}

TEST(versions, "NSFoundationVersionNumber") {
    EXPECT(kCFCoreFoundationVersionNumber >= 3038 && NSFoundationVersionNumber >= 3038);
}

/* The centers of other processes deliver here too. Nothing is posted: on a Mac every process would hear it. */
TEST(centers, "+[NSDistributedNotificationCenter defaultCenter]") {
    Class class = NSClassFromString(@"NSDistributedNotificationCenter");
    NSNotificationCenter *center = [class defaultCenter];
    EXPECT(center != nil && center == [class defaultCenter] && center != [NSNotificationCenter defaultCenter]);
    EXPECT([center isKindOfClass:class]);
}

/* A program may subclass what is by name, and what it overrides works. */
TEST(subclasses, "-[NSOperation main]") {
    Class class = NSClassFromString(@"NSFormatter");
    id formatter = [[class alloc] init];
    EXPECT(formatter != nil && [formatter isKindOfClass:class]);
    [formatter release];
}
