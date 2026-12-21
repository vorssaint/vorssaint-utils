// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>

static id chargeClient(void) {
    static Class clientClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/Versions/A/PowerUI",
               RTLD_LAZY | RTLD_LOCAL);
        clientClass = NSClassFromString(@"PowerUISmartChargeClient");
    });
    SEL initializer = NSSelectorFromString(@"initWithClientName:");
    Method method = class_getInstanceMethod(clientClass, initializer);
    if (!method || strcmp(method_getTypeEncoding(method), "@24@0:8@16")) return nil;
    id __attribute__((ns_returns_retained)) (*initClient)(id __attribute__((ns_consumed)), SEL, NSString *) = (void *)method_getImplementation(method);
    return initClient([clientClass alloc], initializer, @"Vorssaint");
}

static IMP implementation(id client, SEL selector, const char *encoding) {
    if (!client) return NULL;
    Method method = class_getInstanceMethod([client class], selector);
    if (!method || strcmp(method_getTypeEncoding(method), encoding)) return NULL;
    return method_getImplementation(method);
}

// These functions form a closed ABI for the signed helper. No Objective-C
// exception or unvalidated runtime method reaches Swift.
int VorssaintBatteryReadLimit(int *choices, int capacity) {
    @autoreleasepool {
        @try {
            memset(choices, 0, sizeof(int) * capacity);
            id client = chargeClient();
            SEL supported = NSSelectorFromString(@"isMCLSupported");
            BOOL (*supports)(id, SEL) = (void *)implementation(client, supported, "B16@0:8");
            SEL values = NSSelectorFromString(@"availableChargeLimitsWithError:");
            id (*getChoices)(id, SEL, NSError **) = (void *)implementation(client, values, "@24@0:8^@16");
            SEL enabled = NSSelectorFromString(@"isMCLCurrentlyEnabled:");
            unsigned long long (*isEnabled)(id, SEL, NSError **) =
                (void *)implementation(client, enabled, "Q24@0:8^@16");
            SEL limit = NSSelectorFromString(@"getMCLLimitWithError:");
            unsigned char (*getLimit)(id, SEL, NSError **) = (void *)implementation(client, limit, "C24@0:8^@16");
            if (!supports || !supports(client, supported) || !getChoices || !isEnabled || !getLimit ||
                !implementation(client, NSSelectorFromString(@"setMCLLimit:error:"), "B28@0:8C16^@20") ||
                !implementation(client, NSSelectorFromString(@"disableMCL:"), "B24@0:8^@16")) return -1;
            NSError *error = nil;
            id available = getChoices(client, values, &error);
            if (error || ![available isKindOfClass:[NSArray class]] || [available count] == 0 ||
                [available count] > (NSUInteger)capacity) return -1;
            int index = 0;
            for (id number in available) {
                if (![number isKindOfClass:[NSNumber class]]) return -1;
                NSInteger value = [number integerValue];
                if (value < 50 || value > 100) return -1;
                choices[index++] = (int)value;
            }
            BOOL active = isEnabled(client, enabled, &error) != 0;
            if (error) return -1;
            if (!active) return 100;
            int result = getLimit(client, limit, &error);
            return !error && result >= 50 && result <= 100 ? result : -1;
        } @catch (__unused NSException *exception) {
            return -1;
        }
    }
}

int VorssaintBatteryWriteLimit(int value) {
    @autoreleasepool {
        @try {
            if (value < 50 || value > 100) return 0;
            id client = chargeClient();
            NSError *error = nil;
            if (value == 100) {
                SEL selector = NSSelectorFromString(@"disableMCL:");
                BOOL (*disable)(id, SEL, NSError **) = (void *)implementation(client, selector, "B24@0:8^@16");
                return disable && disable(client, selector, &error) && !error;
            }
            SEL selector = NSSelectorFromString(@"setMCLLimit:error:");
            BOOL (*set)(id, SEL, unsigned char, NSError **) =
                (void *)implementation(client, selector, "B28@0:8C16^@20");
            return set && set(client, selector, (unsigned char)value, &error) && !error;
        } @catch (__unused NSException *exception) {
            return 0;
        }
    }
}
