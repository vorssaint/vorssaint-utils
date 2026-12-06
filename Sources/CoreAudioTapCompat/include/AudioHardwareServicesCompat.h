// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#ifndef VORSSAINT_AUDIO_HARDWARE_SERVICES_COMPAT_H
#define VORSSAINT_AUDIO_HARDWARE_SERVICES_COMPAT_H

#import <AudioToolbox/AudioServices.h>
#include <stdbool.h>

// vmvc is a synthesized Audio Hardware Services property. AudioObject APIs
// are not an equivalent replacement: devices may expose only individual
// channel controls, and AHS supplies the virtual main volume and its scaling.
// Airband uses these AHS entry points. Keep their deprecated-but-required
// compatibility boundary local rather than changing the property's semantics.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static inline OSStatus VorssaintReadVirtualMainVolume(AudioObjectID device, Float32 * _Nonnull volume) {
    AudioObjectPropertyAddress address = {
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain
    };
    if (!AudioHardwareServiceHasProperty(device, &address)) return kAudioHardwareUnknownPropertyError;
    UInt32 size = sizeof(*volume);
    return AudioHardwareServiceGetPropertyData(device, &address, 0, NULL, &size, volume);
}

static inline bool VorssaintCanSetVirtualMainVolume(AudioObjectID device) {
    AudioObjectPropertyAddress address = {
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain
    };
    if (!AudioHardwareServiceHasProperty(device, &address)) return false;
    Boolean settable = false;
    return AudioHardwareServiceIsPropertySettable(device, &address, &settable) == noErr && settable;
}

static inline OSStatus VorssaintWriteVirtualMainVolume(AudioObjectID device, Float32 volume) {
    AudioObjectPropertyAddress address = {
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain
    };
    return AudioHardwareServiceSetPropertyData(device, &address, 0, NULL, sizeof(volume), &volume);
}

#pragma clang diagnostic pop
#endif
