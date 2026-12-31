// SPDX-License-Identifier: GPL-3.0-or-later
import AudioToolbox
import Foundation
import SoftwareVolumePCM

enum SoftwareVolumeFormatTests {
    // Model two aggregates rejected by the bridge and a third with a valid pair.
    enum HAL {
        static func channels(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> [UInt32] {
            device == 2 ? [2, 4] : [2, 2]
        }
        static func read(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         into value: inout UInt32) -> Bool {
            value = kAudioDeviceTransportTypeAggregate
            return selector == kAudioDevicePropertyTransportType
        }
        static func aggregateMap(_ device: AudioObjectID) -> [UInt32]? {
            device == 3 ? [2, 1] : nil
        }
        static func nativeOutputConfiguration(_ device: AudioObjectID, capacity: UInt32) -> Data? {
            guard capacity == (device == 2 ? 6 : 4) else { return nil }
            var format = vs_format_default(device == 1 ? 2 : capacity)
            if device == 2 {
                let header: [UInt32] = [kAudioChannelLayoutTag_MPEG_5_1_A, 0, 0]
                guard let layout = normalizedLayout(header.withUnsafeBytes { Data($0) }),
                      layout.withUnsafeBytes({ vs_format_layout(&format, $0.baseAddress!, $0.count) }) != 0
                else { return nil }
            }
            return withUnsafeBytes(of: &format) { Data($0) }
        }
    }
    static func run(_ suite: TestSuite) {
        suite.expect(HAL.outputConfiguration(1) == nil && HAL.outputConfiguration(2) == nil,
                     "displaying a native layout does not admit an unsafe aggregate")
        let bridged = HAL.outputConfiguration(3)?.withUnsafeBytes { $0.loadUnaligned(as: VSOutputFormat.self) }
        suite.expect(bridged?.channels == 2, "an eligible display aggregate exposes stereo to apps")
        suite.expect(HAL.outputLayout(3)?.labels.count == 4, "the native layout is preserved when the bridge is off")
        suite.expect(HAL.outputLayout(1)?.isStereo == true, "native stereo badge survives aggregate bridge rejection")
        suite.expect(HAL.outputLayout(2)?.notation == "5.1", "native surround badge survives aggregate bridge rejection")
        let layouts: [(UInt32, UInt32, UInt32)] = [
            (kAudioChannelLayoutTag_Stereo, 0, 2),
            (kAudioChannelLayoutTag_MPEG_5_1_A, 0, 6),
            (kAudioChannelLayoutTag_MPEG_7_1_A, 0, 8),
            (kAudioChannelLayoutTag_UseChannelBitmap, AudioChannelBitmap.bit_Left.rawValue | AudioChannelBitmap.bit_Right.rawValue, 2)
        ]
        for (tag, bitmap, channels) in layouts {
            let header: [UInt32] = [tag, bitmap, 0]
            let data = header.withUnsafeBytes { Data($0) }
            guard let expanded = HAL.normalizedLayout(data) else {
                suite.expect(false, "a standard Core Audio layout expands")
                continue
            }
            var format = vs_format_default(channels)
            let valid = expanded.withUnsafeBytes { vs_format_layout(&format, $0.baseAddress!, $0.count) }
            suite.expect(valid != 0, "expanded stereo/5.1/7.1/bitmap layout is accepted by the actual driver protocol")
        }
        suite.expect(HAL.normalizedLayout(Data(repeating: 0, count: 8)) == nil,
                     "truncated channel-layout metadata fails before reading its header")
        for language in AppLanguage.allCases {
            let stereo = VirtualOutputStrings.outputLayout(.init(labels: [1,2]), language: language)
            let surround = VirtualOutputStrings.outputLayout(.init(labels: [1,2,3,4,5,6]), language: language)
            suite.expect(!stereo.title.isEmpty && !stereo.help.isEmpty && surround.title == "5.1",
                         "active-layout badge is localized and preserves the standard channel notation")
        }
    }
}
