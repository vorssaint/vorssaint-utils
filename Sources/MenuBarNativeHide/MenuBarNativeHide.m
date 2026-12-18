// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Adapted from Hidden Bar (https://github.com/consolelabs/hidden), MIT License:
// Copyright (c) 2019 Dwarves Foundation
// Copyright (c) 2026 Console Labs
// See Resources/LICENSE-HiddenBar.txt for license details.

#import "include/MenuBarNativeHide.h"
#import <dlfcn.h>
#import <objc/message.h>

static NSString *const VSMenuBarNativeHideErrorDomain = @"VSMenuBarNativeHide";

static NSError *VSMenuBarNativeHideError(NSString *reason) {
    return [NSError errorWithDomain:VSMenuBarNativeHideErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSString *const VSFrameworkPath = @"/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore";
static NSString *const VSConfigurationClassName = @"MBAssessmentModeConfiguration";
static NSString *const VSAssertionClassName = @"MBAssessmentModeAssertion";

static SEL VSConfigurationInit(void) { return @selector(initWithAllowedSystemItems:allowedBundleIdentifiers:); }
static SEL VSActivate(void) { return @selector(activateWithConfiguration:completionHandler:); }
static SEL VSInvalidate(void) { return @selector(invalidate); }

BOOL VSMenuBarNativeHideIsAvailable(void) {
    if (!dlopen(VSFrameworkPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL)) {
        return NO;
    }
    Class configuration = NSClassFromString(VSConfigurationClassName);
    Class assertion = NSClassFromString(VSAssertionClassName);
    return configuration && assertion
        && [configuration instancesRespondToSelector:VSConfigurationInit()]
        && [assertion instancesRespondToSelector:VSActivate()]
        && [assertion instancesRespondToSelector:VSInvalidate()];
}

void VSMenuBarNativeHideActivate(NSArray<NSNumber *> *allowedSystemItems,
                                 NSArray<NSString *> *allowedBundleIdentifiers,
                                 void (^completion)(id _Nullable assertion, NSError * _Nullable error)) {
    void (^finish)(id, NSError *) = ^(id assertion, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(assertion, error); });
    };
    if (!VSMenuBarNativeHideIsAvailable()) {
        finish(nil, VSMenuBarNativeHideError(@"MenuBarClientCore is unavailable on this macOS"));
        return;
    }
    @try {
        id configuration = ((id (*)(id, SEL, NSArray *, NSArray *))objc_msgSend)(
            [NSClassFromString(VSConfigurationClassName) alloc], VSConfigurationInit(),
            [allowedSystemItems copy], [allowedBundleIdentifiers copy]);
        id assertion = [[NSClassFromString(VSAssertionClassName) alloc] init];
        if (!configuration || !assertion) {
            finish(nil, VSMenuBarNativeHideError(@"Could not create menu bar visibility configuration"));
            return;
        }
        ((void (*)(id, SEL, id, void (^)(NSError *)))objc_msgSend)(
            assertion, VSActivate(), configuration, ^(NSError *error) {
                finish(error ? nil : assertion, error);
            });
    } @catch (NSException *exception) {
        finish(nil, VSMenuBarNativeHideError([NSString stringWithFormat:@"%@: %@", exception.name, exception.reason]));
    }
}

void VSMenuBarNativeHideInvalidate(id assertion) {
    @try {
        if ([assertion respondsToSelector:VSInvalidate()]) {
            ((void (*)(id, SEL))objc_msgSend)(assertion, VSInvalidate());
        }
    } @catch (NSException *exception) {
        NSLog(@"MenuBarNativeHide: invalidate raised %@: %@", exception.name, exception.reason);
    }
}
