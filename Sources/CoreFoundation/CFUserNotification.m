/* SPDX-License-Identifier: BSD-2-Clause */
/* The service that shows alerts to a person is not there (docs/requirements/binary-interface.md §8). */
#import <Foundation/NSObject.h>

#include <CoreFoundation/CFUserNotification.h>

#include "TqInternal.h"

const CFStringRef kCFUserNotificationIconURLKey = CFSTR("IconURL");
const CFStringRef kCFUserNotificationSoundURLKey = CFSTR("SoundURL");
const CFStringRef kCFUserNotificationLocalizationURLKey = CFSTR("LocalizationURL");
const CFStringRef kCFUserNotificationAlertHeaderKey = CFSTR("AlertHeader");
const CFStringRef kCFUserNotificationAlertMessageKey = CFSTR("AlertMessage");
const CFStringRef kCFUserNotificationDefaultButtonTitleKey = CFSTR("DefaultButtonTitle");
const CFStringRef kCFUserNotificationAlternateButtonTitleKey = CFSTR("AlternateButtonTitle");
const CFStringRef kCFUserNotificationOtherButtonTitleKey = CFSTR("OtherButtonTitle");
const CFStringRef kCFUserNotificationProgressIndicatorValueKey = CFSTR("ProgressIndicatorValue");
const CFStringRef kCFUserNotificationPopUpTitlesKey = CFSTR("PopUpTitles");
const CFStringRef kCFUserNotificationTextFieldTitlesKey = CFSTR("TextFieldTitles");
const CFStringRef kCFUserNotificationCheckBoxTitlesKey = CFSTR("CheckBoxTitles");
const CFStringRef kCFUserNotificationTextFieldValuesKey = CFSTR("TextFieldValues");
const CFStringRef kCFUserNotificationPopUpSelectionKey = CFSTR("PopUpSelection");
const CFStringRef kCFUserNotificationAlertTopMostKey = CFSTR("AlertTopMost");
const CFStringRef kCFUserNotificationKeyboardTypesKey = CFSTR("KeyboardTypes");

enum { NoService = -1 };

CFTypeID CFUserNotificationGetTypeID(void) { return TqTypeUserNotification; }
CFUserNotificationRef CFUserNotificationCreate(CFAllocatorRef allocator, CFTimeInterval timeout, CFOptionFlags flags, SInt32 *error, CFDictionaryRef dictionary) {
    (void)allocator, (void)timeout, (void)flags, (void)dictionary;
    if (error)
        *error = NoService;
    return NULL;
}
SInt32 CFUserNotificationReceiveResponse(CFUserNotificationRef alert, CFTimeInterval timeout, CFOptionFlags *response) {
    (void)alert, (void)timeout, (void)response;
    return NoService;
}
CFStringRef CFUserNotificationGetResponseValue(CFUserNotificationRef alert, CFStringRef key, CFIndex index) {
    (void)alert, (void)key, (void)index;
    return NULL;
}
CFDictionaryRef CFUserNotificationGetResponseDictionary(CFUserNotificationRef alert) {
    (void)alert;
    return NULL;
}
SInt32 CFUserNotificationUpdate(CFUserNotificationRef alert, CFTimeInterval timeout, CFOptionFlags flags, CFDictionaryRef dictionary) {
    (void)alert, (void)timeout, (void)flags, (void)dictionary;
    return NoService;
}
SInt32 CFUserNotificationCancel(CFUserNotificationRef alert) {
    (void)alert;
    return NoService;
}
CFRunLoopSourceRef CFUserNotificationCreateRunLoopSource(CFAllocatorRef allocator, CFUserNotificationRef alert, CFUserNotificationCallBack callout, CFIndex order) {
    (void)allocator, (void)alert, (void)callout, (void)order;
    return NULL;
}
SInt32 CFUserNotificationDisplayNotice(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef localization, CFStringRef header,
                                       CFStringRef message, CFStringRef button) {
    return CFUserNotificationDisplayAlert(timeout, flags, icon, sound, localization, header, message, button, NULL, NULL, NULL);
}
SInt32 CFUserNotificationDisplayAlert(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef localization, CFStringRef header,
                                      CFStringRef message, CFStringRef button, CFStringRef alternate, CFStringRef other, CFOptionFlags *response) {
    (void)timeout, (void)flags, (void)icon, (void)sound, (void)localization, (void)header, (void)message, (void)button, (void)alternate, (void)other, (void)response;
    return NoService;
}
