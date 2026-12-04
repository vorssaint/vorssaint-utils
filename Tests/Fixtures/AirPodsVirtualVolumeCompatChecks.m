// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#import <AudioToolbox/AudioServices.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

// Model the documented service-only property. A raw AudioObject query has
// no vmvc control even though the service can synthesize it from channels.
static int serviceReads, serviceWrites, rawCalls;
static Float32 logicalVolume = 0.31f;
static Boolean ServiceHas(AudioObjectID device, const AudioObjectPropertyAddress *address) {
    return device == 100 && address->mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume
        && address->mScope == kAudioObjectPropertyScopeOutput && address->mElement == 0;
}
static OSStatus ServiceGet(AudioObjectID device, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier, UInt32 *size, void *data) {
    assert(ServiceHas(device, address));
    assert(*size == sizeof(Float32));
    serviceReads++;
    *(Float32 *)data = logicalVolume;
    return noErr;
}
static OSStatus ServiceSettable(AudioObjectID device, const AudioObjectPropertyAddress *address,
                                Boolean *settable) {
    assert(ServiceHas(device, address));
    *settable = true;
    return noErr;
}
static OSStatus ServiceSet(AudioObjectID device, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier, UInt32 size, const void *data) {
    assert(ServiceHas(device, address));
    assert(size == sizeof(Float32));
    serviceWrites++;
    logicalVolume = *(const Float32 *)data;
    return noErr;
}
static Boolean RawHas(AudioObjectID device, const AudioObjectPropertyAddress *address) {
    rawCalls++; return false;
}
static OSStatus RawGet(AudioObjectID device, const AudioObjectPropertyAddress *address,
                       UInt32 qualifierSize, const void *qualifier, UInt32 *size, void *data) {
    rawCalls++; return kAudioHardwareUnknownPropertyError;
}
static OSStatus RawSettable(AudioObjectID device, const AudioObjectPropertyAddress *address,
                            Boolean *settable) {
    rawCalls++; *settable = false; return kAudioHardwareUnknownPropertyError;
}
static OSStatus RawSet(AudioObjectID device, const AudioObjectPropertyAddress *address,
                       UInt32 qualifierSize, const void *qualifier, UInt32 size, const void *data) {
    rawCalls++; return kAudioHardwareUnknownPropertyError;
}
#define AudioHardwareServiceHasProperty ServiceHas
#define AudioHardwareServiceGetPropertyData ServiceGet
#define AudioHardwareServiceIsPropertySettable ServiceSettable
#define AudioHardwareServiceSetPropertyData ServiceSet
#define AudioObjectHasProperty RawHas
#define AudioObjectGetPropertyData RawGet
#define AudioObjectIsPropertySettable RawSettable
#define AudioObjectSetPropertyData RawSet
#import "../../Sources/CoreAudioTapCompat/include/AudioHardwareServicesCompat.h"

int main(void) {
    Float32 value = -1;
    assert(VorssaintCanSetVirtualMainVolume(100));
    assert(VorssaintReadVirtualMainVolume(100, &value) == noErr);
    assert(fabsf(value - 0.31f) < 0.0001f);
    assert(VorssaintWriteVirtualMainVolume(100, 0.45f) == noErr);
    assert(VorssaintReadVirtualMainVolume(100, &value) == noErr);
    assert(fabsf(value - 0.45f) < 0.0001f);
    assert(!VorssaintCanSetVirtualMainVolume(200));
    assert(VorssaintReadVirtualMainVolume(200, &value) == kAudioHardwareUnknownPropertyError);
    assert(serviceReads == 2 && serviceWrites == 1 && rawCalls == 0);
    puts("AirPods virtual volume compatibility: OK");
    return 0;
}
