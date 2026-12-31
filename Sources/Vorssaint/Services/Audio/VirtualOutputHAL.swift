// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint Audio contributors
import CoreAudio
import AudioToolbox
import Foundation
import SoftwareVolumePCM

enum VirtualOutputHAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout T,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var property = address(selector, scope: scope), size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, $0) == noErr
        }
    }
    @discardableResult static func write<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, value: T,
                                           scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> OSStatus {
        var property = address(selector, scope: scope), value = value
        return withUnsafePointer(to: &value) {
            AudioObjectSetPropertyData(object, &property, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }
    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var property = address(selector, scope: scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &result) == noErr else { return [] }
        return result
    }
    static func device(_ uid: String) -> AudioObjectID? {
        var property = address(kAudioHardwarePropertyTranslateUIDToDevice), qualifier = uid as CFString
        var result = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafePointer(to: &qualifier) {
            AudioObjectGetPropertyData(system, &property, UInt32(MemoryLayout<CFString>.size), $0, &size, &result)
        }
        return status == noErr && result != 0 ? result : nil
    }
    static func uid(_ device: AudioObjectID) -> String? {
        var value: CFString = "" as CFString
        return read(device, kAudioDevicePropertyDeviceUID, into: &value) ? value as String : nil
    }
    static func defaultUID(_ selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> String? {
        var value = AudioObjectID(0)
        return read(system, selector, into: &value) ? uid(value) : nil
    }
    @discardableResult static func select(_ uid: String, selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> Bool {
        guard let device = device(uid) else { return false }
        return write(system, selector, value: device) == noErr
    }
    static func outputLevel(_ device: AudioObjectID) -> Double? {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            var value: Float32 = 0
            if read(device, selector, into: &value, scope: kAudioObjectPropertyScopeOutput), value.isFinite {
                return Double(min(1, max(0, value)))
            }
        }
        return nil
    }
    static func setOutputLevel(_ device: AudioObjectID, level: Double) -> Bool {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            if write(device, selector, value: Float32(level), scope: kAudioObjectPropertyScopeOutput) == noErr { return true }
        }
        return false
    }
    static func outputDecibels(_ device: AudioObjectID) -> Double? {
        var value: Float32 = 0
        guard read(device, kAudioDevicePropertyVolumeDecibels, into: &value, scope: kAudioObjectPropertyScopeOutput),
              value.isFinite else { return nil }
        return Double(min(0, max(-64, value)))
    }
    static func setPerceptualVolume(_ device: AudioObjectID, enabled: Bool) -> Bool {
        let requested = enabled ? kCFBooleanTrue! : kCFBooleanFalse!
        return write(device, 0x76706572, value: requested) == noErr
    }
    static func perceptualVolume(_ device: AudioObjectID) -> Bool? {
        var reference: Unmanaged<CFBoolean>?
        guard read(device, 0x76706572, into: &reference), let reference else { return nil }
        let actual = reference.takeRetainedValue()
        guard CFGetTypeID(actual) == CFBooleanGetTypeID() else { return nil }
        return CFBooleanGetValue(actual)
    }
    static func hasHardwareVolume(_ uid: String) -> Bool {
        guard let device = device(uid) else { return false }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            for element in [AudioObjectPropertyElement(0), 1, 2] {
                var property = address(selector, scope: kAudioObjectPropertyScopeOutput)
                property.mElement = element
                var settable = DarwinBoolean(false)
                if AudioObjectHasProperty(device, &property),
                   AudioObjectIsPropertySettable(device, &property, &settable) == noErr,
                   settable.boolValue { return true }
            }
        }
        return false
    }
    static var requiredComponentBuild: Int {
        VirtualOutputSupport.requiredComponentBuild(bundledBuild: Bundle.main.object(forInfoDictionaryKey: "VorssaintAudioDriverBuild") as? Int)
    }
    private static func installedComponents() -> [(uid: String, info: [String: Any])] {
        [("VorssaintAudio", "com.vorssaint.utils.software-volume.driver", VirtualOutputSupport.deviceUID),
         ("VorssaintAudioFork", "com.vorssaint.audiofork.driver", VirtualOutputSupport.legacyDeviceUID)].compactMap { name, identifier, uid in
            let plist = URL(fileURLWithPath: "/Library/Audio/Plug-Ins/HAL/\(name).driver/Contents/Info.plist")
            guard let data = try? Data(contentsOf: plist),
                  let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == identifier else { return nil }
            return (uid, info)
        }
    }
    static var installedComponentBuild: Int? {
        installedComponents().compactMap { ($0.info["CFBundleVersion"] as? String).flatMap(Int.init) }.max()
    }
    static func componentDevice() -> AudioObjectID? {
        for component in installedComponents() {
            guard let version = component.info["CFBundleVersion"] as? String,
                  (Int(version) ?? 0) >= requiredComponentBuild,
                  let device = device(component.uid) else { continue }
            // Check the loaded implementation, not just the new on-disk plist.
            // A build-5 driver uses a different master-volume curve.
            let selectors: [AudioObjectPropertySelector] = [VirtualOutputSupport.ownerSelector, 0x766b6579, 0x7670636d, 0x76636667]
            if selectors.allSatisfy({ selector in
                var property = address(selector)
                return AudioObjectHasProperty(device, &property)
            }) {
                var reference: Unmanaged<CFNumber>?
                guard read(device, 0x76637276, into: &reference), let reference else { continue }
                let curve = reference.takeRetainedValue()
                var version: Int32 = 0
                guard CFGetTypeID(curve) == CFNumberGetTypeID(),
                      CFNumberGetValue(curve, .sInt32Type, &version), version == 2 else { continue }
                return device
            }
        }
        return nil
    }
    static func installedComponentExists() -> Bool { !installedComponents().isEmpty }
    private static func aggregateMap(_ deviceID: AudioObjectID) -> [UInt32]? {
        var full: Unmanaged<CFArray>?
        var pair: (UInt32, UInt32) = (0, 0)
        guard read(deviceID, kAudioAggregateDevicePropertyFullSubDeviceList, into: &full),
              let members = full?.takeRetainedValue() as? [String],
              inputStreamCount(deviceID) == 0,
              read(deviceID, kAudioDevicePropertyPreferredChannelsForStereo, into: &pair,
                   scope: kAudioObjectPropertyScopeOutput) else { return nil }
        let active = objects(deviceID, kAudioAggregateDevicePropertyActiveSubDeviceList)
        guard active.count == members.count, active.allSatisfy({ member in
            var transport: UInt32 = 0
            return read(member, kAudioDevicePropertyTransportType, into: &transport)
                && [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort].contains(transport)
                && channels(member, scope: kAudioObjectPropertyScopeOutput) == [2]
        }) else { return nil }
        return VirtualOutputSupport.aggregateStereoMap(members: members, active: active.compactMap(uid),
            streams: channels(deviceID, scope: kAudioObjectPropertyScopeOutput), left: pair.0, right: pair.1)
    }

    static func outputConfiguration(_ device: AudioObjectID) -> Data? {
        let capacity = channels(device, scope: kAudioObjectPropertyScopeOutput).reduce(0, +)
        guard capacity >= 2 else { return nil }
        var transport: UInt32 = 0
        guard read(device, kAudioDevicePropertyTransportType, into: &transport) else { return nil }
        if transport == kAudioDeviceTransportTypeAggregate {
            // Expose stereo to apps. Only the physical callback uses the sparse channel map.
            guard aggregateMap(device) != nil else { return nil }
            var stereo = vs_format_default(2)
            return withUnsafeBytes(of: &stereo) { Data($0) }
        }
        return nativeOutputConfiguration(device, capacity: capacity)
    }

    /// The preferred layout may describe fewer audible channels than the
    /// stream's capacity (for example stereo on a six-channel HDMI stream).
    private static func nativeOutputConfiguration(_ device: AudioObjectID, capacity: UInt32) -> Data? {
        guard capacity >= 2 else { return nil }
        var format = vs_format_default(capacity)
        var property = address(kAudioDevicePropertyPreferredChannelLayout, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        if AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr {
            guard size >= 12, size <= 65536 else { return nil }
            var layout = Data(count: Int(size))
            let status = layout.withUnsafeMutableBytes {
                AudioObjectGetPropertyData(device, &property, 0, nil, &size, $0.baseAddress!)
            }
            guard status == noErr, let normalized = normalizedLayout(layout) else { return nil }
            let count = normalized.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) }
            guard count >= 2, count <= capacity, count <= VS_MAX_CHANNELS else { return nil }
            format = vs_format_default(count)
            guard normalized.withUnsafeBytes({ vs_format_layout(&format, $0.baseAddress!, $0.count) }) != 0 else { return nil }
        }
        guard format.channels <= VS_MAX_CHANNELS else { return nil }
        var stereo = [UInt32](repeating: 0, count: 2)
        var stereoProperty = address(kAudioDevicePropertyPreferredChannelsForStereo, scope: kAudioObjectPropertyScopeOutput)
        var stereoSize = UInt32(stereo.count * MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &stereoProperty, 0, nil, &stereoSize, &stereo) == noErr,
           stereo[0] > 0, stereo[1] > 0, stereo[0] <= format.channels, stereo[1] <= format.channels,
           stereo[0] != stereo[1] {
            vs_format_preferred_stereo(&format, stereo[0], stereo[1])
        }
        return withUnsafeBytes(of: &format) { Data($0) }
    }
    private static func normalizedLayout(_ data: Data) -> Data? {
        guard data.count >= 12 else { return nil }
        let tag = data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        if tag == kAudioChannelLayoutTag_UseChannelDescriptions { return data }
        var value = tag == kAudioChannelLayoutTag_UseChannelBitmap
            ? data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) } : tag
        let selector = tag == kAudioChannelLayoutTag_UseChannelBitmap
            ? kAudioFormatProperty_ChannelLayoutForBitmap : kAudioFormatProperty_ChannelLayoutForTag
        var size: UInt32 = 0
        guard AudioFormatGetPropertyInfo(selector, 4, &value, &size) == noErr, size >= 12, size <= 65536 else { return nil }
        var result = Data(count: Int(size))
        let status = result.withUnsafeMutableBytes {
            AudioFormatGetProperty(selector, 4, &value, &size, $0.baseAddress!)
        }
        guard status == noErr else { return nil }
        result.withUnsafeMutableBytes {
            $0.storeBytes(of: kAudioChannelLayoutTag_UseChannelDescriptions, as: UInt32.self)
        }
        return result
    }
    private static func configuredOutput(_ device: AudioObjectID) -> Data? {
        var reference: Unmanaged<CFData>?
        guard read(device, 0x76636667, into: &reference), let reference else { return nil }
        let data = reference.takeRetainedValue()
        guard CFGetTypeID(data) == CFDataGetTypeID(), CFDataGetLength(data) == MemoryLayout<VSOutputFormat>.size else { return nil }
        return data as Data
    }
    static func outputChannelMap(_ device: AudioObjectID, configuration: Data) -> [UInt32]? {
        guard configuration.count == MemoryLayout<VSOutputFormat>.size else { return nil }
        var format = configuration.withUnsafeBytes { $0.loadUnaligned(as: VSOutputFormat.self) }
        let capacity = channels(device, scope: kAudioObjectPropertyScopeOutput).reduce(0, +)
        var transport: UInt32 = 0
        guard read(device, kAudioDevicePropertyTransportType, into: &transport) else { return nil }
        if transport == kAudioDeviceTransportTypeAggregate {
            return format.channels == 2 ? aggregateMap(device) : nil
        }
        var preferred: [UInt32] = [1, 2]
        var property = address(kAudioDevicePropertyPreferredChannelsForStereo, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 8
        let status = preferred.withUnsafeMutableBufferPointer {
            AudioObjectGetPropertyData(device, &property, 0, nil, &size, $0.baseAddress!)
        }
        if status != noErr || size != 8 { preferred = [1, 2] }
        var result = [UInt32](repeating: 0, count: Int(VS_MAX_CHANNELS))
        let valid = preferred.withUnsafeBufferPointer { stereo in
            result.withUnsafeMutableBufferPointer { vs_format_channel_map(&format, capacity, stereo.baseAddress!, $0.baseAddress!) }
        }
        return valid != 0 ? Array(result.prefix(Int(format.channels))) : nil
    }
    static func outputLayout(_ device: AudioObjectID) -> VirtualOutputSupport.OutputLayout? {
        let capacity = channels(device, scope: kAudioObjectPropertyScopeOutput).reduce(0, +)
        if capacity == 1 {
            return .init(labels: [kAudioChannelLabel_Center])
        }
        // The badge describes the current default device, even when it cannot
        // be a bridge target. An active fallback already advertises its layout.
        guard let configuration = nativeOutputConfiguration(device, capacity: capacity),
              configuration.count == MemoryLayout<VSOutputFormat>.size else { return nil }
        var format = configuration.withUnsafeBytes { $0.loadUnaligned(as: VSOutputFormat.self) }
        let labels = withUnsafeBytes(of: &format.descriptions) { bytes in
            bytes.bindMemory(to: AudioChannelDescription.self).prefix(Int(format.channels)).map(\.mChannelLabel)
        }
        return .init(labels: labels)
    }
    static func configureOutput(_ device: AudioObjectID, configuration: Data) -> Bool {
        if configuredOutput(device) == configuration { return true }
        guard write(device, 0x76636667, value: configuration as CFData) == noErr else { return false }
        for _ in 0..<30 {
            if configuredOutput(device) == configuration { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }
    static func restorableOutputs(systemSounds: Bool) -> [String] {
        objects(system, kAudioHardwarePropertyDevices).compactMap { device in
            var alive: UInt32 = 0, hidden: UInt32 = 0, eligible: UInt32 = 0
            let selector = systemSounds ? kAudioDevicePropertyDeviceCanBeDefaultSystemDevice : kAudioDevicePropertyDeviceCanBeDefaultDevice
            guard read(device, kAudioDevicePropertyDeviceIsAlive, into: &alive), alive != 0,
                  read(device, selector, into: &eligible, scope: kAudioObjectPropertyScopeOutput), eligible != 0,
                  let uid = uid(device), !VirtualOutputSupport.isSoftwareOutput(uid) else { return nil }
            _ = read(device, kAudioDevicePropertyIsHidden, into: &hidden)
            return hidden == 0 ? uid : nil
        }
    }
    static func physicalDevices() -> [(uid: String, id: AudioObjectID)] {
        objects(system, kAudioHardwarePropertyDevices).compactMap { device in
            var alive: UInt32 = 0, hidden: UInt32 = 0, transport: UInt32 = 0
            guard read(device, kAudioDevicePropertyDeviceIsAlive, into: &alive), alive != 0,
                  read(device, kAudioDevicePropertyTransportType, into: &transport),
                  transport != kAudioDeviceTransportTypeVirtual,
                  transport != kAudioDeviceTransportTypeAggregate || aggregateMap(device) != nil,
                  let uid = uid(device), channels(device, scope: kAudioObjectPropertyScopeOutput).reduce(0, +) >= 2 else { return nil }
            _ = read(device, kAudioDevicePropertyIsHidden, into: &hidden)
            return hidden == 0 ? (uid, device) : nil
        }
    }
    static func channels(_ object: AudioObjectID, scope: AudioObjectPropertyScope) -> [UInt32] {
        var property = address(kAudioDevicePropertyStreamConfiguration, scope: scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioBufferList>.size else { return [] }
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { bytes.deallocate() }
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, bytes) == noErr else { return [] }
        return UnsafeMutableAudioBufferListPointer(bytes.assumingMemoryBound(to: AudioBufferList.self)).map(\.mNumberChannels)
    }
    /// The HAL guarantees a NULL callback buffer for each disabled stream.
    /// Configure and read back BEFORE AudioDeviceStart; failure means no IO.
    static func setStreamUsage(_ device: AudioObjectID, ioProc: AudioDeviceIOProcID?,
                               scope: AudioObjectPropertyScope, enabled: [UInt32]) -> Bool {
        guard let ioProc, !enabled.isEmpty,
              objects(device, kAudioDevicePropertyStreams, scope: scope).count == enabled.count,
              let offset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn) else { return false }
        let size = offset + enabled.count * MemoryLayout<UInt32>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: max(size, MemoryLayout<AudioHardwareIOProcStreamUsage>.size),
                                                   alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        let usage = raw.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(enabled.count)
        let flags = raw.advanced(by: offset).assumingMemoryBound(to: UInt32.self)
        for index in enabled.indices { flags[index] = enabled[index] }
        var property = address(kAudioDevicePropertyIOProcStreamUsage, scope: scope)
        guard AudioObjectSetPropertyData(device, &property, 0, nil, UInt32(size), raw) == noErr else { return false }
        var returnedSize = UInt32(size)
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &returnedSize, raw) == noErr,
              returnedSize == UInt32(size), usage.pointee.mNumberStreams == UInt32(enabled.count) else { return false }
        return enabled.indices.allSatisfy { flags[$0] == enabled[$0] }
    }
    static func inputStreamCount(_ device: AudioObjectID) -> Int? {
        var property = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr,
              size % UInt32(MemoryLayout<AudioObjectID>.size) == 0 else { return nil }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard objects(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).count == count else { return nil }
        return count
    }
    static func isolatePhysicalOutputInput(_ device: AudioObjectID, ioProc: AudioDeviceIOProcID?) -> Bool {
        guard let count = inputStreamCount(device) else { return false }
        guard let mask = VirtualOutputSupport.inputMask(streamCount: count, source: .physicalOutput(streams: count)) else { return false }
        if mask.isEmpty { return true }
        return setStreamUsage(device, ioProc: ioProc, scope: kAudioObjectPropertyScopeInput, enabled: mask)
    }
    static func isolateProcessTapInput(_ device: AudioObjectID, ioProc: AudioDeviceIOProcID?, physicalUID: String) -> Bool {
        guard let physical = self.device(physicalUID), let count = inputStreamCount(physical) else { return false }
        return isolateInput(device, ioProc: ioProc, source: .processTap(physicalStreams: count))
    }
    static func isolateInput(_ device: AudioObjectID, ioProc: AudioDeviceIOProcID?,
                             source: VirtualOutputSupport.InputSource) -> Bool {
        let count = objects(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).count
        guard let mask = VirtualOutputSupport.inputMask(streamCount: count, source: source) else { return false }
        return setStreamUsage(device, ioProc: ioProc, scope: kAudioObjectPropertyScopeInput, enabled: mask)
    }
    /// Startup diagnostics only; never called by a rendering callback. Do not
    /// include device names, UIDs, PCM or transport capabilities in logs.
    static func outputFormatSummary(_ device: AudioObjectID) -> String {
        objects(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).map { stream in
            var format = AudioStreamBasicDescription()
            guard read(stream, kAudioStreamPropertyVirtualFormat, into: &format) else { return "output format unreadable" }
            return "format=\(format.mFormatID) flags=\(String(format: "0x%08X", format.mFormatFlags)) bits=\(format.mBitsPerChannel) channels=\(format.mChannelsPerFrame) bytesPerFrame=\(format.mBytesPerFrame) rate=\(format.mSampleRate)"
        }.joined(separator: "; ")
    }
    static func floatFormats(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        let streams = objects(device, kAudioDevicePropertyStreams, scope: scope)
        guard !streams.isEmpty else { return false }
        return streams.allSatisfy { stream in
            var format = AudioStreamBasicDescription()
            return read(stream, kAudioStreamPropertyVirtualFormat, into: &format)
                && format.mFormatID == kAudioFormatLinearPCM && format.mBitsPerChannel == 32
                && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
                && format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0
        }
    }
}
