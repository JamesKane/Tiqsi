/* SPDX-License-Identifier: BSD-2-Clause */
/* Written by tools/by-name/make from tools/by-name/table.tsv. */
#include "../CoreFoundation/TqByName.h"

TQ_NAMED NSString *const NSBundleResourceRequestLowDiskSpaceNotification = @"NSBundleResourceRequestLowDiskSpaceNotification";
TQ_NAMED NSString *const NSKeyValueChangeNewKey = @"new";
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
TQ_NAMED NSString *const NSProgressFileOperationKindDownloading = @"NSProgressFileOperationKindDownloading";
TQ_NAMED NSString *const NSProgressKindFile = @"NSProgressKindFile";
TQ_NAMED NSString *const NSURLErrorDomain = @"NSURLErrorDomain";
TQ_NAMED NSString *const NSURLErrorFailingURLPeerTrustErrorKey = @"NSURLErrorFailingURLPeerTrustErrorKey";
TQ_NAMED NSString *const NSURLErrorFailingURLStringErrorKey = @"NSErrorFailingURLStringKey";
TQ_NAMED NSString *const NSUndefinedKeyException = @"NSUnknownKeyException";
TQ_NAMED NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";
TQ_NAMED NSString *const NSUserNotificationDefaultSoundName = @"DefaultSoundName";
TQ_NAMED const float NSURLSessionTaskPriorityHigh = 0.75;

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

TQ_PUBLIC_CLASS @interface NSURLResponse : NSObject
@end
@implementation NSURLResponse
- (id)MIMEType {
    static bool said;
    TqMissing("-[NSURLResponse MIMEType]", &said);
    return 0;
}
- (id)URL {
    static bool said;
    TqMissing("-[NSURLResponse URL]", &said);
    return 0;
}
- (NSInteger)expectedContentLength {
    static bool said;
    TqMissing("-[NSURLResponse expectedContentLength]", &said);
    return 0;
}
- (id)suggestedFilename {
    static bool said;
    TqMissing("-[NSURLResponse suggestedFilename]", &said);
    return 0;
}
- (id)textEncodingName {
    static bool said;
    TqMissing("-[NSURLResponse textEncodingName]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSHTTPURLResponse : NSURLResponse
@end
@implementation NSHTTPURLResponse
+ (id)localizedStringForStatusCode:(NSInteger)a {
    static bool said;
    TqMissing("+[NSHTTPURLResponse localizedStringForStatusCode:]", &said);
    return 0;
}
- (id)allHeaderFields {
    static bool said;
    TqMissing("-[NSHTTPURLResponse allHeaderFields]", &said);
    return 0;
}
- (id)initWithURL:(id)a statusCode:(NSInteger)b HTTPVersion:(id)c headerFields:(id)d {
    static bool said;
    TqMissing("-[NSHTTPURLResponse initWithURL:statusCode:HTTPVersion:headerFields:]", &said);
    [self release];
    return 0;
}
- (NSInteger)statusCode {
    static bool said;
    TqMissing("-[NSHTTPURLResponse statusCode]", &said);
    return 0;
}
- (id)valueForHTTPHeaderField:(id)a {
    static bool said;
    TqMissing("-[NSHTTPURLResponse valueForHTTPHeaderField:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSHost : NSObject
@end
@implementation NSHost
+ (id)currentHost {
    static bool said;
    TqMissing("+[NSHost currentHost]", &said);
    return 0;
}
- (id)address {
    static bool said;
    TqMissing("-[NSHost address]", &said);
    return 0;
}
- (id)addresses {
    static bool said;
    TqMissing("-[NSHost addresses]", &said);
    return 0;
}
- (id)localizedName {
    static bool said;
    TqMissing("-[NSHost localizedName]", &said);
    return 0;
}
- (id)name {
    static bool said;
    TqMissing("-[NSHost name]", &said);
    return 0;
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

TQ_PUBLIC_CLASS @interface NSJSONSerialization : NSObject
@end
@implementation NSJSONSerialization
+ (id)JSONObjectWithData:(id)a options:(NSUInteger)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSJSONSerialization JSONObjectWithData:options:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
+ (id)dataWithJSONObject:(id)a options:(NSUInteger)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSJSONSerialization dataWithJSONObject:options:error:]", &said);
    if (c)
        *c = TqNotBuilt();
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
- (void)setPredicate:(id)a {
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

TQ_PUBLIC_CLASS @interface NSURLRequest : NSObject
@end
@implementation NSURLRequest
+ (id)requestWithURL:(id)a {
    static bool said;
    TqMissing("+[NSURLRequest requestWithURL:]", &said);
    return 0;
}
+ (id)requestWithURL:(id)a cachePolicy:(NSUInteger)b timeoutInterval:(double)c {
    static bool said;
    TqMissing("+[NSURLRequest requestWithURL:cachePolicy:timeoutInterval:]", &said);
    return 0;
}
- (id)HTTPBody {
    static bool said;
    TqMissing("-[NSURLRequest HTTPBody]", &said);
    return 0;
}
- (id)HTTPMethod {
    static bool said;
    TqMissing("-[NSURLRequest HTTPMethod]", &said);
    return 0;
}
- (id)URL {
    static bool said;
    TqMissing("-[NSURLRequest URL]", &said);
    return 0;
}
- (id)allHTTPHeaderFields {
    static bool said;
    TqMissing("-[NSURLRequest allHTTPHeaderFields]", &said);
    return 0;
}
- (NSUInteger)cachePolicy {
    static bool said;
    TqMissing("-[NSURLRequest cachePolicy]", &said);
    return 0;
}
- (id)initWithURL:(id)a {
    static bool said;
    TqMissing("-[NSURLRequest initWithURL:]", &said);
    [self release];
    return 0;
}
- (NSUInteger)networkServiceType {
    static bool said;
    TqMissing("-[NSURLRequest networkServiceType]", &said);
    return 0;
}
- (double)timeoutInterval {
    static bool said;
    TqMissing("-[NSURLRequest timeoutInterval]", &said);
    return 0;
}
- (id)valueForHTTPHeaderField:(id)a {
    static bool said;
    TqMissing("-[NSURLRequest valueForHTTPHeaderField:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSMutableURLRequest : NSURLRequest
@end
@implementation NSMutableURLRequest
- (void)addValue:(id)a forHTTPHeaderField:(id)b {
    static bool said;
    TqMissing("-[NSMutableURLRequest addValue:forHTTPHeaderField:]", &said);
}
- (void)setAllHTTPHeaderFields:(id)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setAllHTTPHeaderFields:]", &said);
}
- (void)setAllowsCellularAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setAllowsCellularAccess:]", &said);
}
- (void)setAllowsConstrainedNetworkAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setAllowsConstrainedNetworkAccess:]", &said);
}
- (void)setAllowsExpensiveNetworkAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setAllowsExpensiveNetworkAccess:]", &said);
}
- (void)setCachePolicy:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setCachePolicy:]", &said);
}
- (void)setHTTPBody:(id)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setHTTPBody:]", &said);
}
- (void)setHTTPBodyStream:(id)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setHTTPBodyStream:]", &said);
}
- (void)setHTTPMethod:(id)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setHTTPMethod:]", &said);
}
- (void)setNetworkServiceType:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setNetworkServiceType:]", &said);
}
- (void)setTimeoutInterval:(double)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setTimeoutInterval:]", &said);
}
- (void)setURL:(id)a {
    static bool said;
    TqMissing("-[NSMutableURLRequest setURL:]", &said);
}
- (void)setValue:(id)a forHTTPHeaderField:(id)b {
    static bool said;
    TqMissing("-[NSMutableURLRequest setValue:forHTTPHeaderField:]", &said);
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

TQ_PUBLIC_CLASS @interface NSOperation : NSObject
@end
@implementation NSOperation
- (void)cancel {
    static bool said;
    TqMissing("-[NSOperation cancel]", &said);
}
- (id)completionBlock {
    static bool said;
    TqMissing("-[NSOperation completionBlock]", &said);
    return 0;
}
- (BOOL)isCancelled {
    static bool said;
    TqMissing("-[NSOperation isCancelled]", &said);
    return 0;
}
- (BOOL)isFinished {
    static bool said;
    TqMissing("-[NSOperation isFinished]", &said);
    return 0;
}
- (void)main {
    static bool said;
    TqMissing("-[NSOperation main]", &said);
}
- (id)name {
    static bool said;
    TqMissing("-[NSOperation name]", &said);
    return 0;
}
- (void)setCompletionBlock:(id)a {
    static bool said;
    TqMissing("-[NSOperation setCompletionBlock:]", &said);
}
- (void)setName:(id)a {
    static bool said;
    TqMissing("-[NSOperation setName:]", &said);
}
- (void)start {
    static bool said;
    TqMissing("-[NSOperation start]", &said);
}
- (double)threadPriority {
    static bool said;
    TqMissing("-[NSOperation threadPriority]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSOperationQueue : NSObject
@end
@implementation NSOperationQueue
+ (id)currentQueue {
    return nil;
}
+ (id)mainQueue {
    static bool said;
    TqMissing("+[NSOperationQueue mainQueue]", &said);
    return 0;
}
- (void)addOperation:(id)a {
    static bool said;
    TqMissing("-[NSOperationQueue addOperation:]", &said);
}
- (void)addOperationWithBlock:(id)a {
    static bool said;
    TqMissing("-[NSOperationQueue addOperationWithBlock:]", &said);
}
- (void)cancelAllOperations {
    static bool said;
    TqMissing("-[NSOperationQueue cancelAllOperations]", &said);
}
- (BOOL)isSuspended {
    static bool said;
    TqMissing("-[NSOperationQueue isSuspended]", &said);
    return 0;
}
- (id)name {
    static bool said;
    TqMissing("-[NSOperationQueue name]", &said);
    return 0;
}
- (id)operations {
    static bool said;
    TqMissing("-[NSOperationQueue operations]", &said);
    return 0;
}
- (id)progress {
    static bool said;
    TqMissing("-[NSOperationQueue progress]", &said);
    return 0;
}
- (void)setMaxConcurrentOperationCount:(NSInteger)a {
    static bool said;
    TqMissing("-[NSOperationQueue setMaxConcurrentOperationCount:]", &said);
}
- (void)setName:(id)a {
    static bool said;
    TqMissing("-[NSOperationQueue setName:]", &said);
}
- (void)setSuspended:(BOOL)a {
    static bool said;
    TqMissing("-[NSOperationQueue setSuspended:]", &said);
}
- (void)waitUntilAllOperationsAreFinished {
    static bool said;
    TqMissing("-[NSOperationQueue waitUntilAllOperationsAreFinished]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSPredicate : NSObject
@end
@implementation NSPredicate
+ (id)predicateWithBlock:(id)a {
    static bool said;
    TqMissing("+[NSPredicate predicateWithBlock:]", &said);
    return 0;
}
+ (id)predicateWithFormat:(id)a {
    static bool said;
    TqMissing("+[NSPredicate predicateWithFormat:]", &said);
    return 0;
}
- (BOOL)evaluateWithObject:(id)a {
    static bool said;
    TqMissing("-[NSPredicate evaluateWithObject:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSProgress : NSObject
@end
@implementation NSProgress
+ (id)progressWithTotalUnitCount:(NSInteger)a {
    static bool said;
    TqMissing("+[NSProgress progressWithTotalUnitCount:]", &said);
    return 0;
}
- (void)cancel {
    static bool said;
    TqMissing("-[NSProgress cancel]", &said);
}
- (id)fileURL {
    static bool said;
    TqMissing("-[NSProgress fileURL]", &said);
    return 0;
}
- (BOOL)isCancelled {
    static bool said;
    TqMissing("-[NSProgress isCancelled]", &said);
    return 0;
}
- (BOOL)isFinished {
    static bool said;
    TqMissing("-[NSProgress isFinished]", &said);
    return 0;
}
- (BOOL)isIndeterminate {
    static bool said;
    TqMissing("-[NSProgress isIndeterminate]", &said);
    return 0;
}
- (BOOL)isPaused {
    static bool said;
    TqMissing("-[NSProgress isPaused]", &said);
    return 0;
}
- (id)kind {
    static bool said;
    TqMissing("-[NSProgress kind]", &said);
    return 0;
}
- (id)localizedDescription {
    static bool said;
    TqMissing("-[NSProgress localizedDescription]", &said);
    return 0;
}
- (void)pause {
    static bool said;
    TqMissing("-[NSProgress pause]", &said);
}
- (void)publish {
    static bool said;
    TqMissing("-[NSProgress publish]", &said);
}
- (void)resignCurrent {
    static bool said;
    TqMissing("-[NSProgress resignCurrent]", &said);
}
- (void)resume {
    static bool said;
    TqMissing("-[NSProgress resume]", &said);
}
- (void)setCancellable:(BOOL)a {
    static bool said;
    TqMissing("-[NSProgress setCancellable:]", &said);
}
- (void)setCancellationHandler:(id)a {
    static bool said;
    TqMissing("-[NSProgress setCancellationHandler:]", &said);
}
- (void)setCompletedUnitCount:(NSInteger)a {
    static bool said;
    TqMissing("-[NSProgress setCompletedUnitCount:]", &said);
}
- (void)setEstimatedTimeRemaining:(id)a {
    static bool said;
    TqMissing("-[NSProgress setEstimatedTimeRemaining:]", &said);
}
- (void)setFileOperationKind:(id)a {
    static bool said;
    TqMissing("-[NSProgress setFileOperationKind:]", &said);
}
- (void)setFileURL:(id)a {
    static bool said;
    TqMissing("-[NSProgress setFileURL:]", &said);
}
- (void)setKind:(id)a {
    static bool said;
    TqMissing("-[NSProgress setKind:]", &said);
}
- (void)setLocalizedDescription:(id)a {
    static bool said;
    TqMissing("-[NSProgress setLocalizedDescription:]", &said);
}
- (void)setPausable:(BOOL)a {
    static bool said;
    TqMissing("-[NSProgress setPausable:]", &said);
}
- (void)setThroughput:(id)a {
    static bool said;
    TqMissing("-[NSProgress setThroughput:]", &said);
}
- (void)setTotalUnitCount:(NSInteger)a {
    static bool said;
    TqMissing("-[NSProgress setTotalUnitCount:]", &said);
}
- (void)unpublish {
    static bool said;
    TqMissing("-[NSProgress unpublish]", &said);
}
- (id)userInfo {
    static bool said;
    TqMissing("-[NSProgress userInfo]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSRegularExpression : NSObject
@end
@implementation NSRegularExpression
+ (id)regularExpressionWithPattern:(id)a options:(NSUInteger)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSRegularExpression regularExpressionWithPattern:options:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
- (id)firstMatchInString:(id)a options:(NSUInteger)b range:(NSRange)c {
    static bool said;
    TqMissing("-[NSRegularExpression firstMatchInString:options:range:]", &said);
    return 0;
}
- (id)matchesInString:(id)a options:(NSUInteger)b range:(NSRange)c {
    static bool said;
    TqMissing("-[NSRegularExpression matchesInString:options:range:]", &said);
    return 0;
}
- (NSUInteger)options {
    static bool said;
    TqMissing("-[NSRegularExpression options]", &said);
    return 0;
}
- (id)stringByReplacingMatchesInString:(id)a options:(NSUInteger)b range:(NSRange)c withTemplate:(id)d {
    static bool said;
    TqMissing("-[NSRegularExpression stringByReplacingMatchesInString:options:range:withTemplate:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSScanner : NSObject
@end
@implementation NSScanner
+ (id)scannerWithString:(id)a {
    static bool said;
    TqMissing("+[NSScanner scannerWithString:]", &said);
    return 0;
}
- (BOOL)caseSensitive {
    static bool said;
    TqMissing("-[NSScanner caseSensitive]", &said);
    return 0;
}
- (id)initWithString:(id)a {
    static bool said;
    TqMissing("-[NSScanner initWithString:]", &said);
    [self release];
    return 0;
}
- (BOOL)isAtEnd {
    static bool said;
    TqMissing("-[NSScanner isAtEnd]", &said);
    return 0;
}
- (BOOL)scanDouble:(double *)a {
    static bool said;
    TqMissing("-[NSScanner scanDouble:]", &said);
    return 0;
}
- (BOOL)scanHexInt:(unsigned int *)a {
    static bool said;
    TqMissing("-[NSScanner scanHexInt:]", &said);
    return 0;
}
- (BOOL)scanHexLongLong:(NSUInteger *)a {
    static bool said;
    TqMissing("-[NSScanner scanHexLongLong:]", &said);
    return 0;
}
- (BOOL)scanInt:(int *)a {
    static bool said;
    TqMissing("-[NSScanner scanInt:]", &said);
    return 0;
}
- (BOOL)scanInteger:(long long *)a {
    static bool said;
    TqMissing("-[NSScanner scanInteger:]", &said);
    return 0;
}
- (BOOL)scanString:(id)a intoString:(id *)b {
    static bool said;
    TqMissing("-[NSScanner scanString:intoString:]", &said);
    return 0;
}
- (void)setCaseSensitive:(BOOL)a {
    static bool said;
    TqMissing("-[NSScanner setCaseSensitive:]", &said);
}
- (void)setLocale:(id)a {
    static bool said;
    TqMissing("-[NSScanner setLocale:]", &said);
}
- (id)string {
    static bool said;
    TqMissing("-[NSScanner string]", &said);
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

TQ_PUBLIC_CLASS @interface NSSortDescriptor : NSObject
@end
@implementation NSSortDescriptor
+ (id)sortDescriptorWithKey:(id)a ascending:(BOOL)b {
    static bool said;
    TqMissing("+[NSSortDescriptor sortDescriptorWithKey:ascending:]", &said);
    return 0;
}
+ (id)sortDescriptorWithKey:(id)a ascending:(BOOL)b selector:(SEL)c {
    static bool said;
    TqMissing("+[NSSortDescriptor sortDescriptorWithKey:ascending:selector:]", &said);
    return 0;
}
- (BOOL)ascending {
    static bool said;
    TqMissing("-[NSSortDescriptor ascending]", &said);
    return 0;
}
- (id)initWithCoder:(id)a {
    static bool said;
    TqMissing("-[NSSortDescriptor initWithCoder:]", &said);
    [self release];
    return 0;
}
- (id)key {
    static bool said;
    TqMissing("-[NSSortDescriptor key]", &said);
    return 0;
}
- (SEL)selector {
    static bool said;
    TqMissing("-[NSSortDescriptor selector]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSTask : NSObject
@end
@implementation NSTask
+ (id)launchedTaskWithExecutableURL:(id)a arguments:(id)b error:(NSError **)c terminationHandler:(id)d {
    static bool said;
    TqMissing("+[NSTask launchedTaskWithExecutableURL:arguments:error:terminationHandler:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
+ (id)launchedTaskWithLaunchPath:(id)a arguments:(id)b {
    static bool said;
    TqMissing("+[NSTask launchedTaskWithLaunchPath:arguments:]", &said);
    return 0;
}
- (id)arguments {
    static bool said;
    TqMissing("-[NSTask arguments]", &said);
    return 0;
}
- (id)currentDirectoryPath {
    static bool said;
    TqMissing("-[NSTask currentDirectoryPath]", &said);
    return 0;
}
- (id)environment {
    static bool said;
    TqMissing("-[NSTask environment]", &said);
    return 0;
}
- (id)executableURL {
    static bool said;
    TqMissing("-[NSTask executableURL]", &said);
    return 0;
}
- (BOOL)isRunning {
    static bool said;
    TqMissing("-[NSTask isRunning]", &said);
    return 0;
}
- (void)launch {
    static bool said;
    TqMissing("-[NSTask launch]", &said);
}
- (BOOL)launchAndReturnError:(NSError **)a {
    static bool said;
    TqMissing("-[NSTask launchAndReturnError:]", &said);
    if (a)
        *a = TqNotBuilt();
    return 0;
}
- (int)processIdentifier {
    static bool said;
    TqMissing("-[NSTask processIdentifier]", &said);
    return 0;
}
- (BOOL)resume {
    static bool said;
    TqMissing("-[NSTask resume]", &said);
    return 0;
}
- (void)setArguments:(id)a {
    static bool said;
    TqMissing("-[NSTask setArguments:]", &said);
}
- (void)setCurrentDirectoryPath:(id)a {
    static bool said;
    TqMissing("-[NSTask setCurrentDirectoryPath:]", &said);
}
- (void)setEnvironment:(id)a {
    static bool said;
    TqMissing("-[NSTask setEnvironment:]", &said);
}
- (void)setExecutableURL:(id)a {
    static bool said;
    TqMissing("-[NSTask setExecutableURL:]", &said);
}
- (void)setLaunchPath:(id)a {
    static bool said;
    TqMissing("-[NSTask setLaunchPath:]", &said);
}
- (void)setStandardError:(id)a {
    static bool said;
    TqMissing("-[NSTask setStandardError:]", &said);
}
- (void)setStandardInput:(id)a {
    static bool said;
    TqMissing("-[NSTask setStandardInput:]", &said);
}
- (void)setStandardOutput:(id)a {
    static bool said;
    TqMissing("-[NSTask setStandardOutput:]", &said);
}
- (void)setTerminationHandler:(id)a {
    static bool said;
    TqMissing("-[NSTask setTerminationHandler:]", &said);
}
- (id)standardOutput {
    static bool said;
    TqMissing("-[NSTask standardOutput]", &said);
    return 0;
}
- (BOOL)suspend {
    static bool said;
    TqMissing("-[NSTask suspend]", &said);
    return 0;
}
- (void)terminate {
    static bool said;
    TqMissing("-[NSTask terminate]", &said);
}
- (int)terminationStatus {
    static bool said;
    TqMissing("-[NSTask terminationStatus]", &said);
    return 0;
}
- (id)waitUntilExit {
    static bool said;
    TqMissing("-[NSTask waitUntilExit]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSURLComponents : NSObject
@end
@implementation NSURLComponents
- (id)URL {
    static bool said;
    TqMissing("-[NSURLComponents URL]", &said);
    return 0;
}
- (id)host {
    static bool said;
    TqMissing("-[NSURLComponents host]", &said);
    return 0;
}
- (id)initWithString:(id)a {
    static bool said;
    TqMissing("-[NSURLComponents initWithString:]", &said);
    [self release];
    return 0;
}
- (id)initWithURL:(id)a resolvingAgainstBaseURL:(BOOL)b {
    static bool said;
    TqMissing("-[NSURLComponents initWithURL:resolvingAgainstBaseURL:]", &said);
    [self release];
    return 0;
}
- (id)password {
    static bool said;
    TqMissing("-[NSURLComponents password]", &said);
    return 0;
}
- (id)path {
    static bool said;
    TqMissing("-[NSURLComponents path]", &said);
    return 0;
}
- (id)port {
    static bool said;
    TqMissing("-[NSURLComponents port]", &said);
    return 0;
}
- (id)query {
    static bool said;
    TqMissing("-[NSURLComponents query]", &said);
    return 0;
}
- (id)queryItems {
    static bool said;
    TqMissing("-[NSURLComponents queryItems]", &said);
    return 0;
}
- (id)scheme {
    static bool said;
    TqMissing("-[NSURLComponents scheme]", &said);
    return 0;
}
- (void)setHost:(id)a {
    static bool said;
    TqMissing("-[NSURLComponents setHost:]", &said);
}
- (void)setPassword:(id)a {
    static bool said;
    TqMissing("-[NSURLComponents setPassword:]", &said);
}
- (void)setPath:(id)a {
    static bool said;
    TqMissing("-[NSURLComponents setPath:]", &said);
}
- (void)setQueryItems:(id)a {
    static bool said;
    TqMissing("-[NSURLComponents setQueryItems:]", &said);
}
- (id)string {
    static bool said;
    TqMissing("-[NSURLComponents string]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSURLConnection : NSObject
@end
@implementation NSURLConnection
+ (void)sendAsynchronousRequest:(id)a queue:(id)b completionHandler:(id)c {
    static bool said;
    TqMissing("+[NSURLConnection sendAsynchronousRequest:queue:completionHandler:]", &said);
    TqAnswerLater(c, 3);
}
+ (id)sendSynchronousRequest:(id)a returningResponse:(id *)b error:(NSError **)c {
    static bool said;
    TqMissing("+[NSURLConnection sendSynchronousRequest:returningResponse:error:]", &said);
    if (c)
        *c = TqNotBuilt();
    return 0;
}
- (void)cancel {
    static bool said;
    TqMissing("-[NSURLConnection cancel]", &said);
}
- (id)currentRequest {
    static bool said;
    TqMissing("-[NSURLConnection currentRequest]", &said);
    return 0;
}
- (id)initWithRequest:(id)a delegate:(id)b startImmediately:(BOOL)c {
    static bool said;
    TqMissing("-[NSURLConnection initWithRequest:delegate:startImmediately:]", &said);
    [self release];
    return 0;
}
- (id)originalRequest {
    static bool said;
    TqMissing("-[NSURLConnection originalRequest]", &said);
    return 0;
}
- (void)scheduleInRunLoop:(id)a forMode:(id)b {
    static bool said;
    TqMissing("-[NSURLConnection scheduleInRunLoop:forMode:]", &said);
}
- (void)start {
    static bool said;
    TqMissing("-[NSURLConnection start]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSURLCredential : NSObject
@end
@implementation NSURLCredential
- (void *)identity {
    static bool said;
    TqMissing("-[NSURLCredential identity]", &said);
    return 0;
}
- (id)password {
    static bool said;
    TqMissing("-[NSURLCredential password]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSURLProtocol : NSObject
@end
@implementation NSURLProtocol
+ (BOOL)canInitWithRequest:(id)a {
    static bool said;
    TqMissing("+[NSURLProtocol canInitWithRequest:]", &said);
    return 0;
}
+ (id)canonicalRequestForRequest:(id)a {
    static bool said;
    TqMissing("+[NSURLProtocol canonicalRequestForRequest:]", &said);
    return 0;
}
- (id)client {
    static bool said;
    TqMissing("-[NSURLProtocol client]", &said);
    return 0;
}
- (id)request {
    static bool said;
    TqMissing("-[NSURLProtocol request]", &said);
    return 0;
}
- (void)startLoading {
    static bool said;
    TqMissing("-[NSURLProtocol startLoading]", &said);
}
- (void)stopLoading {
    static bool said;
    TqMissing("-[NSURLProtocol stopLoading]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSURLQueryItem : NSObject
@end
@implementation NSURLQueryItem
+ (id)queryItemWithName:(id)a value:(id)b {
    static bool said;
    TqMissing("+[NSURLQueryItem queryItemWithName:value:]", &said);
    return 0;
}
- (id)initWithName:(id)a value:(id)b {
    static bool said;
    TqMissing("-[NSURLQueryItem initWithName:value:]", &said);
    [self release];
    return 0;
}
- (id)name {
    static bool said;
    TqMissing("-[NSURLQueryItem name]", &said);
    return 0;
}
- (id)value {
    static bool said;
    TqMissing("-[NSURLQueryItem value]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSURLSession : NSObject
@end
@implementation NSURLSession
+ (id)sessionWithConfiguration:(id)a {
    static bool said;
    TqMissing("+[NSURLSession sessionWithConfiguration:]", &said);
    return 0;
}
+ (id)sessionWithConfiguration:(id)a delegate:(id)b delegateQueue:(id)c {
    static bool said;
    TqMissing("+[NSURLSession sessionWithConfiguration:delegate:delegateQueue:]", &said);
    return 0;
}
+ (id)sharedSession {
    static bool said;
    TqMissing("+[NSURLSession sharedSession]", &said);
    return 0;
}
- (id)configuration {
    static bool said;
    TqMissing("-[NSURLSession configuration]", &said);
    return 0;
}
- (id)dataTaskWithRequest:(id)a {
    static bool said;
    TqMissing("-[NSURLSession dataTaskWithRequest:]", &said);
    return 0;
}
- (id)dataTaskWithRequest:(id)a completionHandler:(id)b {
    static bool said;
    TqMissing("-[NSURLSession dataTaskWithRequest:completionHandler:]", &said);
    return (TqAnswerLater(b, 3), nil);
}
- (id)dataTaskWithURL:(id)a completionHandler:(id)b {
    static bool said;
    TqMissing("-[NSURLSession dataTaskWithURL:completionHandler:]", &said);
    return (TqAnswerLater(b, 3), nil);
}
- (id)delegate {
    static bool said;
    TqMissing("-[NSURLSession delegate]", &said);
    return 0;
}
- (id)downloadTaskWithRequest:(id)a {
    static bool said;
    TqMissing("-[NSURLSession downloadTaskWithRequest:]", &said);
    return 0;
}
- (void)finishTasksAndInvalidate {
    static bool said;
    TqMissing("-[NSURLSession finishTasksAndInvalidate]", &said);
}
- (void)flushWithCompletionHandler:(id)a {
    static bool said;
    TqMissing("-[NSURLSession flushWithCompletionHandler:]", &said);
    TqAnswerLater(a, 0);
}
- (void)getAllTasksWithCompletionHandler:(id)a {
    static bool said;
    TqMissing("-[NSURLSession getAllTasksWithCompletionHandler:]", &said);
    TqAnswerLater(a, -1);
}
- (void)invalidateAndCancel {
    static bool said;
    TqMissing("-[NSURLSession invalidateAndCancel]", &said);
}
- (id)uploadTaskWithStreamedRequest:(id)a {
    static bool said;
    TqMissing("-[NSURLSession uploadTaskWithStreamedRequest:]", &said);
    return 0;
}
- (id)webSocketTaskWithURL:(id)a {
    static bool said;
    TqMissing("-[NSURLSession webSocketTaskWithURL:]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSURLSessionConfiguration : NSObject
@end
@implementation NSURLSessionConfiguration
+ (id)backgroundSessionConfigurationWithIdentifier:(id)a {
    static bool said;
    TqMissing("+[NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:]", &said);
    return 0;
}
+ (id)defaultSessionConfiguration {
    static bool said;
    TqMissing("+[NSURLSessionConfiguration defaultSessionConfiguration]", &said);
    return 0;
}
+ (id)ephemeralSessionConfiguration {
    static bool said;
    TqMissing("+[NSURLSessionConfiguration ephemeralSessionConfiguration]", &said);
    return 0;
}
- (id)identifier {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration identifier]", &said);
    return 0;
}
- (NSUInteger)networkServiceType {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration networkServiceType]", &said);
    return 0;
}
- (void)setAllowsCellularAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setAllowsCellularAccess:]", &said);
}
- (void)setAllowsConstrainedNetworkAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setAllowsConstrainedNetworkAccess:]", &said);
}
- (void)setAllowsExpensiveNetworkAccess:(BOOL)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setAllowsExpensiveNetworkAccess:]", &said);
}
- (void)setHTTPAdditionalHeaders:(id)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setHTTPAdditionalHeaders:]", &said);
}
- (void)setHTTPShouldSetCookies:(BOOL)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setHTTPShouldSetCookies:]", &said);
}
- (void)setNetworkServiceType:(NSUInteger)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setNetworkServiceType:]", &said);
}
- (void)setProtocolClasses:(id)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setProtocolClasses:]", &said);
}
- (void)setTimeoutIntervalForRequest:(double)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setTimeoutIntervalForRequest:]", &said);
}
- (void)setTimeoutIntervalForResource:(double)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setTimeoutIntervalForResource:]", &said);
}
- (void)setURLCredentialStorage:(id)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setURLCredentialStorage:]", &said);
}
- (void)setWaitsForConnectivity:(BOOL)a {
    static bool said;
    TqMissing("-[NSURLSessionConfiguration setWaitsForConnectivity:]", &said);
}
@end

TQ_PUBLIC_CLASS @interface NSURLSessionWebSocketMessage : NSObject
@end
@implementation NSURLSessionWebSocketMessage
- (id)data {
    static bool said;
    TqMissing("-[NSURLSessionWebSocketMessage data]", &said);
    return 0;
}
- (id)initWithData:(id)a {
    static bool said;
    TqMissing("-[NSURLSessionWebSocketMessage initWithData:]", &said);
    [self release];
    return 0;
}
- (id)initWithString:(id)a {
    static bool said;
    TqMissing("-[NSURLSessionWebSocketMessage initWithString:]", &said);
    [self release];
    return 0;
}
- (id)string {
    static bool said;
    TqMissing("-[NSURLSessionWebSocketMessage string]", &said);
    return 0;
}
- (NSInteger)type {
    static bool said;
    TqMissing("-[NSURLSessionWebSocketMessage type]", &said);
    return 0;
}
@end

TQ_PUBLIC_CLASS @interface NSUndoManager : NSObject
@end
@implementation NSUndoManager
- (void)beginUndoGrouping {
    static bool said;
    TqMissing("-[NSUndoManager beginUndoGrouping]", &said);
}
- (BOOL)canRedo {
    static bool said;
    TqMissing("-[NSUndoManager canRedo]", &said);
    return 0;
}
- (BOOL)canUndo {
    static bool said;
    TqMissing("-[NSUndoManager canUndo]", &said);
    return 0;
}
- (void)disableUndoRegistration {
    static bool said;
    TqMissing("-[NSUndoManager disableUndoRegistration]", &said);
}
- (void)enableUndoRegistration {
    static bool said;
    TqMissing("-[NSUndoManager enableUndoRegistration]", &said);
}
- (void)endUndoGrouping {
    static bool said;
    TqMissing("-[NSUndoManager endUndoGrouping]", &said);
}
- (BOOL)isUndoRegistrationEnabled {
    static bool said;
    TqMissing("-[NSUndoManager isUndoRegistrationEnabled]", &said);
    return 0;
}
- (void)redo {
    static bool said;
    TqMissing("-[NSUndoManager redo]", &said);
}
- (id)redoActionName {
    static bool said;
    TqMissing("-[NSUndoManager redoActionName]", &said);
    return 0;
}
- (void)removeAllActions {
    static bool said;
    TqMissing("-[NSUndoManager removeAllActions]", &said);
}
- (void)removeAllActionsWithTarget:(id)a {
    static bool said;
    TqMissing("-[NSUndoManager removeAllActionsWithTarget:]", &said);
}
- (void)setActionName:(id)a {
    static bool said;
    TqMissing("-[NSUndoManager setActionName:]", &said);
}
- (void)undo {
    static bool said;
    TqMissing("-[NSUndoManager undo]", &said);
}
- (id)undoActionName {
    static bool said;
    TqMissing("-[NSUndoManager undoActionName]", &said);
    return 0;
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

TQ_PUBLIC_CLASS @interface NSValueTransformer : NSObject
@end
@implementation NSValueTransformer
+ (BOOL)allowsReverseTransformation {
    static bool said;
    TqMissing("+[NSValueTransformer allowsReverseTransformation]", &said);
    return 0;
}
+ (void)setValueTransformer:(id)a forName:(id)b {
    static bool said;
    TqMissing("+[NSValueTransformer setValueTransformer:forName:]", &said);
}
+ (Class)transformedValueClass {
    static bool said;
    TqMissing("+[NSValueTransformer transformedValueClass]", &said);
    return 0;
}
+ (id)valueTransformerForName:(id)a {
    static bool said;
    TqMissing("+[NSValueTransformer valueTransformerForName:]", &said);
    return 0;
}
- (id)reverseTransformedValue:(id)a {
    static bool said;
    TqMissing("-[NSValueTransformer reverseTransformedValue:]", &said);
    return 0;
}
- (id)transformedValue:(id)a {
    static bool said;
    TqMissing("-[NSValueTransformer transformedValue:]", &said);
    return 0;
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
