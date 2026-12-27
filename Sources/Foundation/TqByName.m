/* SPDX-License-Identifier: BSD-2-Clause */
/* Written by tools/by-name/make from tools/by-name/table.tsv. */
#include "../CoreFoundation/TqByName.h"

TQ_NAMED NSString *const NSBundleResourceRequestLowDiskSpaceNotification = @"NSBundleResourceRequestLowDiskSpaceNotification";
TQ_NAMED NSString *const NSKeyedArchiveRootObjectKey = @"root";
TQ_NAMED NSString *const NSMetadataItemFSContentChangeDateKey = @"kMDItemFSContentChangeDate";
TQ_NAMED NSString *const NSMetadataItemFSNameKey = @"kMDItemFSName";
TQ_NAMED NSString *const NSMetadataItemFSSizeKey = @"kMDItemFSSize";
TQ_NAMED NSString *const NSMetadataItemURLKey = @"kMDItemURL";
TQ_NAMED NSString *const NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope = @"NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope";
TQ_NAMED NSString *const NSMetadataQueryDidFinishGatheringNotification = @"NSMetadataQueryDidFinishGatheringNotification";
TQ_NAMED NSString *const NSMetadataQueryDidStartGatheringNotification = @"NSMetadataQueryDidStartGatheringNotification";
TQ_NAMED NSString *const NSMetadataQueryDidUpdateNotification = @"NSMetadataQueryDidUpdateNotification";
TQ_NAMED NSString *const NSMetadataQueryGatheringProgressNotification = @"NSMetadataQueryGatheringProgressNotification";
TQ_NAMED NSString *const NSMetadataQueryUbiquitousDataScope = @"NSMetadataQueryUbiquitousDataScope";
TQ_NAMED NSString *const NSMetadataQueryUbiquitousDocumentsScope = @"NSMetadataQueryUbiquitousDocumentsScope";
TQ_NAMED NSString *const NSMetadataUbiquitousItemDownloadingStatusCurrent = @"NSMetadataUbiquitousItemDownloadingStatusCurrent";
TQ_NAMED NSString *const NSMetadataUbiquitousItemDownloadingStatusDownloaded = @"NSMetadataUbiquitousItemDownloadingStatusDownloaded";
TQ_NAMED NSString *const NSMetadataUbiquitousItemDownloadingStatusKey = @"NSMetadataUbiquitousItemDownloadingStatusKey";
TQ_NAMED NSString *const NSMetadataUbiquitousItemDownloadingStatusNotDownloaded = @"NSMetadataUbiquitousItemDownloadingStatusNotDownloaded";
TQ_NAMED NSString *const NSMetadataUbiquitousItemURLInLocalContainerKey = @"NSMetadataUbiquitousItemURLInLocalContainerKey";
TQ_NAMED NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";
TQ_NAMED NSString *const NSUserNotificationDefaultSoundName = @"DefaultSoundName";

TQ_NAMED int NSExtensionMain(int a, char *b[]) {
    static bool said;
    TqMissing("NSExtensionMain", &said);
    return 1;
}

TQ_PUBLIC_CLASS @interface NSAffineTransform : NSObject
@end
@implementation NSAffineTransform
+ (id)transform {
    static bool said;
    TqMissing("+[NSAffineTransform transform]", &said);
    return 0;
}
- (void)invert {
    static bool said;
    TqMissing("-[NSAffineTransform invert]", &said);
}
- (void)rotateByDegrees:(double)a {
    static bool said;
    TqMissing("-[NSAffineTransform rotateByDegrees:]", &said);
}
- (void)scaleBy:(double)a {
    static bool said;
    TqMissing("-[NSAffineTransform scaleBy:]", &said);
}
- (void)scaleXBy:(double)a yBy:(double)b {
    static bool said;
    TqMissing("-[NSAffineTransform scaleXBy:yBy:]", &said);
}
- (void)translateXBy:(double)a yBy:(double)b {
    static bool said;
    TqMissing("-[NSAffineTransform translateXBy:yBy:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSAppleEventDescriptor : NSObject
@end
@implementation NSAppleEventDescriptor
+ (id)descriptorWithBoolean:(BOOL)a {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor descriptorWithBoolean:]", &said);
    return 0;
}
+ (id)descriptorWithDescriptorType:(unsigned int)a bytes:(const void *)b length:(NSUInteger)c {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor descriptorWithDescriptorType:bytes:length:]", &said);
    return 0;
}
+ (id)descriptorWithInt32:(int)a {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor descriptorWithInt32:]", &said);
    return 0;
}
+ (id)descriptorWithString:(id)a {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor descriptorWithString:]", &said);
    return 0;
}
+ (id)descriptorWithTypeCode:(unsigned int)a {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor descriptorWithTypeCode:]", &said);
    return 0;
}
+ (id)listDescriptor {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor listDescriptor]", &said);
    return 0;
}
+ (id)recordDescriptor {
    static bool said;
    TqMissing("+[NSAppleEventDescriptor recordDescriptor]", &said);
    return 0;
}
- (const void *)aeDesc {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor aeDesc]", &said);
    return 0;
}
- (id)attributeDescriptorForKeyword:(unsigned int)a {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor attributeDescriptorForKeyword:]", &said);
    return 0;
}
- (BOOL)booleanValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor booleanValue]", &said);
    return 0;
}
- (id)data {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor data]", &said);
    return 0;
}
- (id)dateValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor dateValue]", &said);
    return 0;
}
- (double)doubleValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor doubleValue]", &said);
    return 0;
}
- (unsigned int)enumCodeValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor enumCodeValue]", &said);
    return 0;
}
- (unsigned int)eventID {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor eventID]", &said);
    return 0;
}
- (id)initWithDescriptorType:(unsigned int)a data:(id)b {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor initWithDescriptorType:data:]", &said);
    [self release];
    return 0;
}
- (void)insertDescriptor:(id)a atIndex:(NSInteger)b {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor insertDescriptor:atIndex:]", &said);
}
- (int)int32Value {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor int32Value]", &said);
    return 0;
}
- (NSInteger)numberOfItems {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor numberOfItems]", &said);
    return 0;
}
- (id)paramDescriptorForKeyword:(unsigned int)a {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor paramDescriptorForKeyword:]", &said);
    return 0;
}
- (void)setDescriptor:(id)a forKeyword:(unsigned int)b {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor setDescriptor:forKeyword:]", &said);
}
- (void)setParamDescriptor:(id)a forKeyword:(unsigned int)b {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor setParamDescriptor:forKeyword:]", &said);
}
- (id)stringValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor stringValue]", &said);
    return 0;
}
- (unsigned int)typeCodeValue {
    static bool said;
    TqMissing("-[NSAppleEventDescriptor typeCodeValue]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSAppleEventManager : NSObject
@end
@implementation NSAppleEventManager
+ (id)sharedAppleEventManager {
    static bool said;
    TqMissing("+[NSAppleEventManager sharedAppleEventManager]", &said);
    return 0;
}
- (id)currentAppleEvent {
    return nil;
}
- (void)removeEventHandlerForEventClass:(unsigned int)a andEventID:(unsigned int)b {
    static bool said;
    TqMissing("-[NSAppleEventManager removeEventHandlerForEventClass:andEventID:]", &said);
}
- (id)replyAppleEventForSuspensionID:(void *)a {
    static bool said;
    TqMissing("-[NSAppleEventManager replyAppleEventForSuspensionID:]", &said);
    return 0;
}
- (void)resumeWithSuspensionID:(void *)a {
    static bool said;
    TqMissing("-[NSAppleEventManager resumeWithSuspensionID:]", &said);
}
- (void)setEventHandler:(id)a andSelector:(SEL)b forEventClass:(unsigned int)c andEventID:(unsigned int)d {
    static bool said;
    TqMissing("-[NSAppleEventManager setEventHandler:andSelector:forEventClass:andEventID:]", &said);
}
- (void *)suspendCurrentAppleEvent {
    static bool said;
    TqMissing("-[NSAppleEventManager suspendCurrentAppleEvent]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSAppleScript : NSObject
@end
@implementation NSAppleScript
- (id)executeAndReturnError:(id *)a {
    static bool said;
    TqMissing("-[NSAppleScript executeAndReturnError:]", &said);
    return 0;
}
- (id)initWithContentsOfURL:(id)a error:(NSError **)b {
    static bool said;
    TqMissing("-[NSAppleScript initWithContentsOfURL:error:]", &said);
    if (b)
        *b = TqNotBuilt();
    [self release];
    return 0;
}
- (id)initWithSource:(id)a {
    static bool said;
    TqMissing("-[NSAppleScript initWithSource:]", &said);
    [self release];
    return 0;
}
- (id)source {
    static bool said;
    TqMissing("-[NSAppleScript source]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSFormatter : NSObject
@end
@implementation NSFormatter
- (id)attributedStringForObjectValue:(id)a withDefaultAttributes:(id)b {
    static bool said;
    TqMissing("-[NSFormatter attributedStringForObjectValue:withDefaultAttributes:]", &said);
    return 0;
}
- (id)editingStringForObjectValue:(id)a {
    static bool said;
    TqMissing("-[NSFormatter editingStringForObjectValue:]", &said);
    return 0;
}
- (BOOL)getObjectValue:(id *)a forString:(id)b errorDescription:(id *)c {
    static bool said;
    TqMissing("-[NSFormatter getObjectValue:forString:errorDescription:]", &said);
    return 0;
}
- (BOOL)isPartialStringValid:(id *)a proposedSelectedRange:(NSRange *)b originalString:(id)c originalSelectedRange:(NSRange)d errorDescription:(id *)e {
    static bool said;
    TqMissing("-[NSFormatter isPartialStringValid:proposedSelectedRange:originalString:originalSelectedRange:errorDescription:]", &said);
    return 0;
}
- (id)stringForObjectValue:(id)a {
    static bool said;
    TqMissing("-[NSFormatter stringForObjectValue:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSByteCountFormatter : NSFormatter
@end
@implementation NSByteCountFormatter
+ (id)stringFromByteCount:(NSInteger)a countStyle:(NSInteger)b {
    static bool said;
    TqMissing("+[NSByteCountFormatter stringFromByteCount:countStyle:]", &said);
    return 0;
}
- (void)setZeroPadsFractionDigits:(BOOL)a {
    static bool said;
    TqMissing("-[NSByteCountFormatter setZeroPadsFractionDigits:]", &said);
}
- (id)stringFromByteCount:(NSInteger)a {
    static bool said;
    TqMissing("-[NSByteCountFormatter stringFromByteCount:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSClassDescription : NSObject
@end
@implementation NSClassDescription
@end

TQ_PUBLIC_CLASS @interface NSCoder : NSObject
@end
@implementation NSCoder
- (BOOL)decodeBoolForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeBoolForKey:]", &said);
    return 0;
}
- (const char *)decodeBytesForKey:(id)a returnedLength:(NSUInteger *)b {
    static bool said;
    TqMissing("-[NSCoder decodeBytesForKey:returnedLength:]", &said);
    return 0;
}
- (id)decodeDataObject {
    static bool said;
    TqMissing("-[NSCoder decodeDataObject]", &said);
    return 0;
}
- (double)decodeDoubleForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeDoubleForKey:]", &said);
    return 0;
}
- (int)decodeInt32ForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeInt32ForKey:]", &said);
    return 0;
}
- (NSInteger)decodeInt64ForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeInt64ForKey:]", &said);
    return 0;
}
- (NSInteger)decodeIntegerForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeIntegerForKey:]", &said);
    return 0;
}
- (id)decodeObjectForKey:(id)a {
    static bool said;
    TqMissing("-[NSCoder decodeObjectForKey:]", &said);
    return 0;
}
- (id)decodeObjectOfClass:(Class)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder decodeObjectOfClass:forKey:]", &said);
    return 0;
}
- (id)decodeObjectOfClasses:(id)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder decodeObjectOfClasses:forKey:]", &said);
    return 0;
}
- (void)encodeBool:(BOOL)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeBool:forKey:]", &said);
}
- (void)encodeBytes:(const char *)a length:(NSUInteger)b forKey:(id)c {
    static bool said;
    TqMissing("-[NSCoder encodeBytes:length:forKey:]", &said);
}
- (void)encodeConditionalObject:(id)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeConditionalObject:forKey:]", &said);
}
- (void)encodeDataObject:(id)a {
    static bool said;
    TqMissing("-[NSCoder encodeDataObject:]", &said);
}
- (void)encodeDouble:(double)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeDouble:forKey:]", &said);
}
- (void)encodeInt32:(int)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeInt32:forKey:]", &said);
}
- (void)encodeInt64:(NSInteger)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeInt64:forKey:]", &said);
}
- (void)encodeInteger:(NSInteger)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeInteger:forKey:]", &said);
}
- (void)encodeObject:(id)a forKey:(id)b {
    static bool said;
    TqMissing("-[NSCoder encodeObject:forKey:]", &said);
}
- (id)error {
    static bool said;
    TqMissing("-[NSCoder error]", &said);
    return 0;
}
- (BOOL)requiresSecureCoding {
    static bool said;
    TqMissing("-[NSCoder requiresSecureCoding]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSDateFormatter : NSFormatter
@end
@implementation NSDateFormatter
+ (id)dateFormatFromTemplate:(id)a options:(NSUInteger)b locale:(id)c {
    static bool said;
    TqMissing("+[NSDateFormatter dateFormatFromTemplate:options:locale:]", &said);
    return 0;
}
+ (id)localizedStringFromDate:(id)a dateStyle:(NSUInteger)b timeStyle:(NSUInteger)c {
    static bool said;
    TqMissing("+[NSDateFormatter localizedStringFromDate:dateStyle:timeStyle:]", &said);
    return 0;
}
- (id)AMSymbol {
    static bool said;
    TqMissing("-[NSDateFormatter AMSymbol]", &said);
    return 0;
}
- (id)PMSymbol {
    static bool said;
    TqMissing("-[NSDateFormatter PMSymbol]", &said);
    return 0;
}
- (id)dateFormat {
    static bool said;
    TqMissing("-[NSDateFormatter dateFormat]", &said);
    return 0;
}
- (id)dateFromString:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter dateFromString:]", &said);
    return 0;
}
- (id)monthSymbols {
    static bool said;
    TqMissing("-[NSDateFormatter monthSymbols]", &said);
    return 0;
}
- (void)setCalendar:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter setCalendar:]", &said);
}
- (void)setDateFormat:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter setDateFormat:]", &said);
}
- (void)setDateStyle:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSDateFormatter setDateStyle:]", &said);
}
- (void)setFormatterBehavior:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSDateFormatter setFormatterBehavior:]", &said);
}
- (void)setLocale:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter setLocale:]", &said);
}
- (void)setTimeStyle:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSDateFormatter setTimeStyle:]", &said);
}
- (void)setTimeZone:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter setTimeZone:]", &said);
}
- (id)shortMonthSymbols {
    static bool said;
    TqMissing("-[NSDateFormatter shortMonthSymbols]", &said);
    return 0;
}
- (id)shortStandaloneMonthSymbols {
    static bool said;
    TqMissing("-[NSDateFormatter shortStandaloneMonthSymbols]", &said);
    return 0;
}
- (id)standaloneMonthSymbols {
    static bool said;
    TqMissing("-[NSDateFormatter standaloneMonthSymbols]", &said);
    return 0;
}
- (id)stringFromDate:(id)a {
    static bool said;
    TqMissing("-[NSDateFormatter stringFromDate:]", &said);
    return 0;
}
- (id)veryShortWeekdaySymbols {
    static bool said;
    TqMissing("-[NSDateFormatter veryShortWeekdaySymbols]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUnit : NSObject
@end
@implementation NSUnit
@end

TQ_PUBLIC_CLASS @interface NSDimension : NSUnit
@end
@implementation NSDimension
@end

TQ_PUBLIC_CLASS @interface NSDistributedNotificationCenter : NSNotificationCenter
@end
@implementation NSDistributedNotificationCenter
+ (id)defaultCenter {
    static bool said;
    TqMissing("+[NSDistributedNotificationCenter defaultCenter]", &said);
    return TqCenterOver(self, CFNotificationCenterGetDistributedCenter());
}
- (void)addObserver:(id)a selector:(SEL)b name:(id)c object:(id)d suspensionBehavior:(NSUInteger)e {
    [self addObserver:a selector:b name:c object:d];
}
- (void)postNotificationName:(id)a object:(id)b userInfo:(id)c deliverImmediately:(BOOL)d {
    [self postNotificationName:a object:b userInfo:c];
}
- (void)setSuspended:(BOOL)a {
    (void)a;
}
@end

TQ_PUBLIC_CLASS @interface NSFileAccessIntent : NSObject
@end
@implementation NSFileAccessIntent
+ (id)writingIntentWithURL:(id)a options:(NSUInteger)b {
    static bool said;
    TqMissing("+[NSFileAccessIntent writingIntentWithURL:options:]", &said);
    return 0;
}
- (id)URL {
    static bool said;
    TqMissing("-[NSFileAccessIntent URL]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSFileCoordinator : NSObject
@end
@implementation NSFileCoordinator
+ (void)addFilePresenter:(id)a {
    (void)a;
}
+ (id)filePresenters {
    return @[];
}
+ (void)removeFilePresenter:(id)a {
    (void)a;
}
- (void)cancel {
    (void)0;
}
- (void)coordinateAccessWithIntents:(id)a queue:(id)b byAccessor:(id)c {
    static bool said;
    TqMissing("-[NSFileCoordinator coordinateAccessWithIntents:queue:byAccessor:]", &said);
    TqAnswerLater(c, 1);
}
- (void)coordinateReadingItemAtURL:(id)a options:(NSUInteger)b error:(NSError **)c byAccessor:(id)d {
    ((void (^)(NSURL *))d)(a);
}
- (void)coordinateWritingItemAtURL:(id)a options:(NSUInteger)b error:(NSError **)c byAccessor:(id)d {
    ((void (^)(NSURL *))d)(a);
}
- (id)initWithFilePresenter:(id)a {
    return [self init];
}
@end

TQ_PUBLIC_CLASS @interface NSISO8601DateFormatter : NSFormatter
@end
@implementation NSISO8601DateFormatter
- (id)dateFromString:(id)a {
    static bool said;
    TqMissing("-[NSISO8601DateFormatter dateFromString:]", &said);
    return 0;
}
- (void)setTimeZone:(id)a {
    static bool said;
    TqMissing("-[NSISO8601DateFormatter setTimeZone:]", &said);
}
- (id)stringFromDate:(id)a {
    static bool said;
    TqMissing("-[NSISO8601DateFormatter stringFromDate:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSItemProvider : NSObject
@end
@implementation NSItemProvider
- (id)initWithContentsOfURL:(id)a {
    static bool said;
    TqMissing("-[NSItemProvider initWithContentsOfURL:]", &said);
    [self release];
    return 0;
}
- (id)loadDataRepresentationForTypeIdentifier:(id)a completionHandler:(id)b {
    static bool said;
    TqMissing("-[NSItemProvider loadDataRepresentationForTypeIdentifier:completionHandler:]", &said);
    return (TqAnswerLater(b, 2), nil);
}
- (id)registeredTypeIdentifiers {
    static bool said;
    TqMissing("-[NSItemProvider registeredTypeIdentifiers]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSKeyedArchiver : NSCoder
@end
@implementation NSKeyedArchiver
+ (id)archivedDataWithRootObject:(id)a requiringSecureCoding:(BOOL)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSKeyedArchiver archivedDataWithRootObject:requiringSecureCoding:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
- (id)delegate {
    static bool said;
    TqMissing("-[NSKeyedArchiver delegate]", &said);
    return 0;
}
- (id)encodedData {
    static bool said;
    TqMissing("-[NSKeyedArchiver encodedData]", &said);
    return 0;
}
- (void)finishEncoding {
    static bool said;
    TqMissing("-[NSKeyedArchiver finishEncoding]", &said);
}
- (id)initRequiringSecureCoding:(BOOL)a {
    static bool said;
    TqMissing("-[NSKeyedArchiver initRequiringSecureCoding:]", &said);
    [self release];
    return 0;
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSKeyedArchiver setDelegate:]", &said);
}
- (void)setRequiresSecureCoding:(BOOL)a {
    static bool said;
    TqMissing("-[NSKeyedArchiver setRequiresSecureCoding:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSKeyedUnarchiver : NSCoder
@end
@implementation NSKeyedUnarchiver
+ (id)unarchivedObjectOfClass:(Class)a fromData:(id)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSKeyedUnarchiver unarchivedObjectOfClass:fromData:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
+ (id)unarchivedObjectOfClasses:(id)a fromData:(id)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSKeyedUnarchiver unarchivedObjectOfClasses:fromData:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
- (id)delegate {
    static bool said;
    TqMissing("-[NSKeyedUnarchiver delegate]", &said);
    return 0;
}
- (void)finishDecoding {
    static bool said;
    TqMissing("-[NSKeyedUnarchiver finishDecoding]", &said);
}
- (id)initForReadingFromData:(id)a error:(NSError **)b {
    static bool said;
    TqMissing("-[NSKeyedUnarchiver initForReadingFromData:error:]", &said);
    if (b)
        *b = TqNotBuilt();
    [self release];
    return 0;
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSKeyedUnarchiver setDelegate:]", &said);
}
- (void)setRequiresSecureCoding:(BOOL)a {
    static bool said;
    TqMissing("-[NSKeyedUnarchiver setRequiresSecureCoding:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSLayoutConstraint : NSObject
@end
@implementation NSLayoutConstraint
@end

TQ_PUBLIC_CLASS @interface NSMeasurementFormatter : NSFormatter
@end
@implementation NSMeasurementFormatter
- (void)setLocale:(id)a {
    static bool said;
    TqMissing("-[NSMeasurementFormatter setLocale:]", &said);
}
- (void)setUnitOptions:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSMeasurementFormatter setUnitOptions:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSMetadataQuery : NSObject
@end
@implementation NSMetadataQuery
- (id)delegate {
    return nil;
}
- (void)disableUpdates {
    (void)0;
}
- (void)enableUpdates {
    (void)0;
}
- (BOOL)isStopped {
    return YES;
}
- (id)operationQueue {
    return nil;
}
- (id)results {
    return @[];
}
- (void)setDelegate:(id)a {
    (void)a;
}
- (void)setNotificationBatchingInterval:(double)a {
    (void)a;
}
- (void)setOperationQueue:(id)a {
    (void)a;
}
- (void)setSearchScopes:(id)a {
    (void)a;
}
- (void)setSortDescriptors:(id)a {
    (void)a;
}
- (id)sortDescriptors {
    return nil;
}
- (BOOL)startQuery {
    return TqQueryIsEmpty(self);
}
- (void)stopQuery {
    (void)0;
}
@end

TQ_PUBLIC_CLASS @interface NSNetService : NSObject
@end
@implementation NSNetService
- (id)TXTRecordData {
    static bool said;
    TqMissing("-[NSNetService TXTRecordData]", &said);
    return 0;
}
- (id)addresses {
    static bool said;
    TqMissing("-[NSNetService addresses]", &said);
    return 0;
}
- (id)delegate {
    static bool said;
    TqMissing("-[NSNetService delegate]", &said);
    return 0;
}
- (id)domain {
    static bool said;
    TqMissing("-[NSNetService domain]", &said);
    return 0;
}
- (id)hostName {
    static bool said;
    TqMissing("-[NSNetService hostName]", &said);
    return 0;
}
- (id)initWithDomain:(id)a type:(id)b name:(id)c {
    static bool said;
    TqMissing("-[NSNetService initWithDomain:type:name:]", &said);
    [self release];
    return 0;
}
- (id)name {
    static bool said;
    TqMissing("-[NSNetService name]", &said);
    return 0;
}
- (NSInteger)port {
    static bool said;
    TqMissing("-[NSNetService port]", &said);
    return 0;
}
- (void)publish {
    static bool said;
    TqMissing("-[NSNetService publish]", &said);
}
- (void)removeFromRunLoop:(id)a forMode:(id)b {
    static bool said;
    TqMissing("-[NSNetService removeFromRunLoop:forMode:]", &said);
}
- (void)resolveWithTimeout:(double)a {
    static bool said;
    TqMissing("-[NSNetService resolveWithTimeout:]", &said);
}
- (void)scheduleInRunLoop:(id)a forMode:(id)b {
    static bool said;
    TqMissing("-[NSNetService scheduleInRunLoop:forMode:]", &said);
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSNetService setDelegate:]", &said);
}
- (void)startMonitoring {
    static bool said;
    TqMissing("-[NSNetService startMonitoring]", &said);
}
- (void)stop {
    static bool said;
    TqMissing("-[NSNetService stop]", &said);
}
- (void)stopMonitoring {
    static bool said;
    TqMissing("-[NSNetService stopMonitoring]", &said);
}
- (id)type {
    static bool said;
    TqMissing("-[NSNetService type]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSNetServiceBrowser : NSObject
@end
@implementation NSNetServiceBrowser
- (id)delegate {
    static bool said;
    TqMissing("-[NSNetServiceBrowser delegate]", &said);
    return 0;
}
- (void)removeFromRunLoop:(id)a forMode:(id)b {
    static bool said;
    TqMissing("-[NSNetServiceBrowser removeFromRunLoop:forMode:]", &said);
}
- (void)scheduleInRunLoop:(id)a forMode:(id)b {
    static bool said;
    TqMissing("-[NSNetServiceBrowser scheduleInRunLoop:forMode:]", &said);
}
- (void)searchForServicesOfType:(id)a inDomain:(id)b {
    static bool said;
    TqMissing("-[NSNetServiceBrowser searchForServicesOfType:inDomain:]", &said);
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSNetServiceBrowser setDelegate:]", &said);
}
- (void)stop {
    static bool said;
    TqMissing("-[NSNetServiceBrowser stop]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSNumberFormatter : NSFormatter
@end
@implementation NSNumberFormatter
- (id)currencyCode {
    static bool said;
    TqMissing("-[NSNumberFormatter currencyCode]", &said);
    return 0;
}
- (id)decimalSeparator {
    static bool said;
    TqMissing("-[NSNumberFormatter decimalSeparator]", &said);
    return 0;
}
- (id)format {
    static bool said;
    TqMissing("-[NSNumberFormatter format]", &said);
    return 0;
}
- (id)groupingSeparator {
    static bool said;
    TqMissing("-[NSNumberFormatter groupingSeparator]", &said);
    return 0;
}
- (id)maximum {
    static bool said;
    TqMissing("-[NSNumberFormatter maximum]", &said);
    return 0;
}
- (id)negativePrefix {
    static bool said;
    TqMissing("-[NSNumberFormatter negativePrefix]", &said);
    return 0;
}
- (id)negativeSuffix {
    static bool said;
    TqMissing("-[NSNumberFormatter negativeSuffix]", &said);
    return 0;
}
- (id)positivePrefix {
    static bool said;
    TqMissing("-[NSNumberFormatter positivePrefix]", &said);
    return 0;
}
- (id)positiveSuffix {
    static bool said;
    TqMissing("-[NSNumberFormatter positiveSuffix]", &said);
    return 0;
}
- (void)setFormat:(id)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setFormat:]", &said);
}
- (void)setFormatterBehavior:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setFormatterBehavior:]", &said);
}
- (void)setLocale:(id)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setLocale:]", &said);
}
- (void)setMaximum:(id)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setMaximum:]", &said);
}
- (void)setMaximumFractionDigits:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setMaximumFractionDigits:]", &said);
}
- (void)setMinimumFractionDigits:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setMinimumFractionDigits:]", &said);
}
- (void)setMinimumIntegerDigits:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setMinimumIntegerDigits:]", &said);
}
- (void)setNumberStyle:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setNumberStyle:]", &said);
}
- (void)setUsesGroupingSeparator:(BOOL)a {
    static bool said;
    TqMissing("-[NSNumberFormatter setUsesGroupingSeparator:]", &said);
}
- (id)stringFromNumber:(id)a {
    static bool said;
    TqMissing("-[NSNumberFormatter stringFromNumber:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSScriptClassDescription : NSClassDescription
@end
@implementation NSScriptClassDescription
@end

TQ_PUBLIC_CLASS @interface NSScriptCommand : NSObject
@end
@implementation NSScriptCommand
+ (id)currentCommand {
    return nil;
}
- (id)arguments {
    static bool said;
    TqMissing("-[NSScriptCommand arguments]", &said);
    return 0;
}
- (id)directParameter {
    static bool said;
    TqMissing("-[NSScriptCommand directParameter]", &said);
    return 0;
}
- (id)evaluatedArguments {
    static bool said;
    TqMissing("-[NSScriptCommand evaluatedArguments]", &said);
    return 0;
}
- (id)initWithCoder:(id)a {
    static bool said;
    TqMissing("-[NSScriptCommand initWithCoder:]", &said);
    [self release];
    return 0;
}
- (id)initWithCommandDescription:(id)a {
    static bool said;
    TqMissing("-[NSScriptCommand initWithCommandDescription:]", &said);
    [self release];
    return 0;
}
- (id)performDefaultImplementation {
    static bool said;
    TqMissing("-[NSScriptCommand performDefaultImplementation]", &said);
    return 0;
}
- (void)setArguments:(id)a {
    static bool said;
    TqMissing("-[NSScriptCommand setArguments:]", &said);
}
- (void)setScriptErrorNumber:(NSInteger)a {
    static bool said;
    TqMissing("-[NSScriptCommand setScriptErrorNumber:]", &said);
}
- (void)setScriptErrorString:(id)a {
    static bool said;
    TqMissing("-[NSScriptCommand setScriptErrorString:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSScriptObjectSpecifier : NSObject
@end
@implementation NSScriptObjectSpecifier
- (id)descriptor {
    static bool said;
    TqMissing("-[NSScriptObjectSpecifier descriptor]", &said);
    return 0;
}
- (id)initWithCoder:(id)a {
    static bool said;
    TqMissing("-[NSScriptObjectSpecifier initWithCoder:]", &said);
    [self release];
    return 0;
}
- (id)key {
    static bool said;
    TqMissing("-[NSScriptObjectSpecifier key]", &said);
    return 0;
}
- (void)setKey:(id)a {
    static bool said;
    TqMissing("-[NSScriptObjectSpecifier setKey:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSUniqueIDSpecifier : NSScriptObjectSpecifier
@end
@implementation NSUniqueIDSpecifier
- (id)initWithContainerClassDescription:(id)a containerSpecifier:(id)b key:(id)c uniqueID:(id)d {
    static bool said;
    TqMissing("-[NSUniqueIDSpecifier initWithContainerClassDescription:containerSpecifier:key:uniqueID:]", &said);
    [self release];
    return 0;
}
- (void)setUniqueID:(id)a {
    static bool said;
    TqMissing("-[NSUniqueIDSpecifier setUniqueID:]", &said);
}
- (id)uniqueID {
    static bool said;
    TqMissing("-[NSUniqueIDSpecifier uniqueID]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUnitDuration : NSDimension
@end
@implementation NSUnitDuration
+ (id)milliseconds {
    static bool said;
    TqMissing("+[NSUnitDuration milliseconds]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUserActivity : NSObject
@end
@implementation NSUserActivity
- (id)activityType {
    static bool said;
    TqMissing("-[NSUserActivity activityType]", &said);
    return 0;
}
- (void)addUserInfoEntriesFromDictionary:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity addUserInfoEntriesFromDictionary:]", &said);
}
- (void)becomeCurrent {
    static bool said;
    TqMissing("-[NSUserActivity becomeCurrent]", &said);
}
- (id)delegate {
    static bool said;
    TqMissing("-[NSUserActivity delegate]", &said);
    return 0;
}
- (id)initWithActivityType:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity initWithActivityType:]", &said);
    [self release];
    return 0;
}
- (void)invalidate {
    static bool said;
    TqMissing("-[NSUserActivity invalidate]", &said);
}
- (void)resignCurrent {
    static bool said;
    TqMissing("-[NSUserActivity resignCurrent]", &said);
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity setDelegate:]", &said);
}
- (void)setNeedsSave:(BOOL)a {
    static bool said;
    TqMissing("-[NSUserActivity setNeedsSave:]", &said);
}
- (void)setTitle:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity setTitle:]", &said);
}
- (void)setUserInfo:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity setUserInfo:]", &said);
}
- (void)setWebpageURL:(id)a {
    static bool said;
    TqMissing("-[NSUserActivity setWebpageURL:]", &said);
}
- (id)title {
    static bool said;
    TqMissing("-[NSUserActivity title]", &said);
    return 0;
}
- (id)userInfo {
    static bool said;
    TqMissing("-[NSUserActivity userInfo]", &said);
    return 0;
}
- (id)webpageURL {
    static bool said;
    TqMissing("-[NSUserActivity webpageURL]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUserNotification : NSObject
@end
@implementation NSUserNotification
- (NSInteger)activationType {
    static bool said;
    TqMissing("-[NSUserNotification activationType]", &said);
    return 0;
}
- (id)additionalActivationAction {
    static bool said;
    TqMissing("-[NSUserNotification additionalActivationAction]", &said);
    return 0;
}
- (id)identifier {
    static bool said;
    TqMissing("-[NSUserNotification identifier]", &said);
    return 0;
}
- (id)informativeText {
    static bool said;
    TqMissing("-[NSUserNotification informativeText]", &said);
    return 0;
}
- (id)response {
    static bool said;
    TqMissing("-[NSUserNotification response]", &said);
    return 0;
}
- (void)setActionButtonTitle:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setActionButtonTitle:]", &said);
}
- (void)setAdditionalActions:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setAdditionalActions:]", &said);
}
- (void)setContentImage:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setContentImage:]", &said);
}
- (void)setHasActionButton:(BOOL)a {
    static bool said;
    TqMissing("-[NSUserNotification setHasActionButton:]", &said);
}
- (void)setHasReplyButton:(BOOL)a {
    static bool said;
    TqMissing("-[NSUserNotification setHasReplyButton:]", &said);
}
- (void)setIdentifier:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setIdentifier:]", &said);
}
- (void)setInformativeText:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setInformativeText:]", &said);
}
- (void)setOtherButtonTitle:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setOtherButtonTitle:]", &said);
}
- (void)setResponsePlaceholder:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setResponsePlaceholder:]", &said);
}
- (void)setSoundName:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setSoundName:]", &said);
}
- (void)setSubtitle:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setSubtitle:]", &said);
}
- (void)setTitle:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setTitle:]", &said);
}
- (void)setUserInfo:(id)a {
    static bool said;
    TqMissing("-[NSUserNotification setUserInfo:]", &said);
}
- (id)title {
    static bool said;
    TqMissing("-[NSUserNotification title]", &said);
    return 0;
}
- (id)userInfo {
    static bool said;
    TqMissing("-[NSUserNotification userInfo]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUserNotificationAction : NSObject
@end
@implementation NSUserNotificationAction
+ (id)actionWithIdentifier:(id)a title:(id)b {
    static bool said;
    TqMissing("+[NSUserNotificationAction actionWithIdentifier:title:]", &said);
    return 0;
}
- (id)identifier {
    static bool said;
    TqMissing("-[NSUserNotificationAction identifier]", &said);
    return 0;
}
- (id)title {
    static bool said;
    TqMissing("-[NSUserNotificationAction title]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUserNotificationCenter : NSObject
@end
@implementation NSUserNotificationCenter
+ (id)defaultUserNotificationCenter {
    return nil;
}
- (void)delegate {
    static bool said;
    TqMissing("-[NSUserNotificationCenter delegate]", &said);
}
- (void)deliverNotification:(id)a {
    static bool said;
    TqMissing("-[NSUserNotificationCenter deliverNotification:]", &said);
}
- (void)deliveredNotifications {
    static bool said;
    TqMissing("-[NSUserNotificationCenter deliveredNotifications]", &said);
}
- (void)removeAllDeliveredNotifications {
    static bool said;
    TqMissing("-[NSUserNotificationCenter removeAllDeliveredNotifications]", &said);
}
- (void)removeDeliveredNotification:(id)a {
    static bool said;
    TqMissing("-[NSUserNotificationCenter removeDeliveredNotification:]", &said);
}
- (void)setDelegate:(id)a {
    static bool said;
    TqMissing("-[NSUserNotificationCenter setDelegate:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSXPCConnection : NSObject
@end
@implementation NSXPCConnection
- (void)activate {
    static bool said;
    TqMissing("-[NSXPCConnection activate]", &said);
}
- (id)initWithMachServiceName:(id)a options:(NSUInteger)b {
    static bool said;
    TqMissing("-[NSXPCConnection initWithMachServiceName:options:]", &said);
    [self release];
    return 0;
}
- (id)initWithServiceName:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection initWithServiceName:]", &said);
    [self release];
    return 0;
}
- (void)invalidate {
    static bool said;
    TqMissing("-[NSXPCConnection invalidate]", &said);
}
- (int)processIdentifier {
    static bool said;
    TqMissing("-[NSXPCConnection processIdentifier]", &said);
    return 0;
}
- (id)remoteObjectProxy {
    static bool said;
    TqMissing("-[NSXPCConnection remoteObjectProxy]", &said);
    return 0;
}
- (id)remoteObjectProxyWithErrorHandler:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection remoteObjectProxyWithErrorHandler:]", &said);
    return 0;
}
- (void)resume {
    static bool said;
    TqMissing("-[NSXPCConnection resume]", &said);
}
- (void)setCodeSigningRequirement:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setCodeSigningRequirement:]", &said);
}
- (void)setExportedInterface:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setExportedInterface:]", &said);
}
- (void)setExportedObject:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setExportedObject:]", &said);
}
- (void)setInterruptionHandler:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setInterruptionHandler:]", &said);
}
- (void)setInvalidationHandler:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setInvalidationHandler:]", &said);
}
- (void)setRemoteObjectInterface:(id)a {
    static bool said;
    TqMissing("-[NSXPCConnection setRemoteObjectInterface:]", &said);
}
- (void)suspend {
    static bool said;
    TqMissing("-[NSXPCConnection suspend]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSXPCInterface : NSObject
@end
@implementation NSXPCInterface
+ (id)interfaceWithProtocol:(id)a {
    static bool said;
    TqMissing("+[NSXPCInterface interfaceWithProtocol:]", &said);
    return 0;
}
- (id)protocol {
    static bool said;
    TqMissing("-[NSXPCInterface protocol]", &said);
    return 0;
}
- (void)setProtocol:(id)a {
    static bool said;
    TqMissing("-[NSXPCInterface setProtocol:]", &said);
}
@end
