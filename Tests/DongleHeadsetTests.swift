// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DongleHeadsetTests {
    static func run(_ suite: TestSuite) {
        let hyperX = DongleHeadsetProfile.hyperXCloudIIISWireless
        suite.expect(DongleHeadsetProfile.matching(vendorID: 0x03F0, productID: 0x02CC) == hyperX
                     && DongleHeadsetProfile.matching(vendorID: 0x03F0, productID: 0x06BE) == hyperX,
                     "both HyperX Cloud III S dongle revisions are recognized")
        suite.expect(DongleHeadsetProfile.matching(vendorID: 0x03F0, productID: 0x0696) == nil
                     && DongleHeadsetProfile.matching(vendorID: 0x0951, productID: 0x02CC) == nil,
                     "other HyperX products and other vendors' product IDs are left alone")

        let query = hyperX.query
        suite.expect(query.count == 64 && Array(query[0...5]) == [0x0C, 0x02, 0x03, 0x01, 0x00, 0x06]
                     && query[6...].allSatisfy { $0 == 0 },
                     "the query is the 64-byte battery read on report 0x0C")

        func answer(_ level: UInt8, byte4: UInt8 = 0x00, operation: UInt8 = 0x06) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 64)
            bytes[0...6] = [0x0C, 0x02, 0x03, 0x01, byte4, operation, level]
            return bytes
        }
        suite.expect(hyperX.reading(reportID: 0x0C, bytes: answer(0xFF)) == .absent,
                     "the dongle's own 0xFF answer means the headset is out of reach")
        suite.expect(hyperX.reading(reportID: 0x0C, bytes: answer(0xFF, byte4: 0x01)) == .absent,
                     "byte 4 does not decide whether an answer matches")
        suite.expect(hyperX.reading(reportID: 0x0C, bytes: answer(0)) == .present
                     && hyperX.reading(reportID: 0x0C, bytes: answer(100)) == .present,
                     "a battery level, including an empty battery, means the headset answered")
        suite.expect(hyperX.reading(reportID: 0x0C, bytes: answer(101)) == nil
                     && hyperX.reading(reportID: 0x0C, bytes: answer(0xFE)) == nil,
                     "an unknown value is not read as either state")
        suite.expect(hyperX.reading(reportID: 0x0C, bytes: answer(0xFF, operation: 0x07)) == nil,
                     "an answer to another operation is ignored")
        suite.expect(hyperX.reading(reportID: 0x0B, bytes: answer(0xFF)) == nil
                     && hyperX.reading(reportID: 0x0C, bytes: Array(answer(0xFF)[0...5])) == nil,
                     "another report or a truncated one is ignored")
        suite.expect(hyperX.unansweredReading == .present,
                     "with the headset on its answer is not delivered, so silence keeps it selectable")

        var filter = DongleHeadsetPresenceFilter()
        suite.expect(filter.consume(.absent) == nil && filter.state == nil,
                     "one reading is not enough to establish a state")
        suite.expect(filter.consume(.absent) == .absent && filter.state == .absent,
                     "a repeated reading establishes the first state")
        suite.expect(filter.consume(.absent) == nil, "an unchanged state is not reported again")
        suite.expect(filter.consume(.present) == nil && filter.consume(.absent) == nil
                     && filter.state == .absent,
                     "a single different reading does not switch devices")
        suite.expect(filter.consume(.present) == nil && filter.consume(.present) == .present,
                     "two matching readings in a row switch the state")

        let serial = "C1V62900HJ"
        let output = "AppleUSBAudioEngine:HP, Inc:HyperX Cloud III S Wireless:\(serial):1"
        let microphone = "AppleUSBAudioEngine:HP, Inc:HyperX Cloud III S Wireless:\(serial):2"
        let otherDongle = "AppleUSBAudioEngine:HP, Inc:HyperX Cloud III S Wireless:C1V62900ZZ:1"
        let all = ["BuiltInSpeakerDevice", microphone, otherDongle, output, "BuiltInMicrophoneDevice"]
        suite.expect(DongleHeadsetAudioDevice.serial(inUID: output) == serial
                     && DongleHeadsetAudioDevice.serial(inUID: "BuiltInSpeakerDevice") == nil
                     && DongleHeadsetAudioDevice.serial(inUID: "AppleUSBAudioEngine:Vendor:Product::1") == nil,
                     "the serial number is read from a USB audio UID, counting fields from its end")
        suite.expect(DongleHeadsetAudioDevice.uids(serial: serial.lowercased(), product: hyperX.name,
                                                   dongleCount: 2, among: all) == [output, microphone].sorted(),
                     "a dongle with a serial number owns only its own output and microphone")
        suite.expect(DongleHeadsetAudioDevice.uids(serial: nil, product: hyperX.name,
                                                   dongleCount: 1, among: [output, microphone, "BuiltInSpeakerDevice"])
                     == [output, microphone].sorted(),
                     "without a serial number a single dongle is matched by product name")
        suite.expect(DongleHeadsetAudioDevice.uids(serial: nil, product: hyperX.name,
                                                   dongleCount: 2, among: all).isEmpty,
                     "without a serial number two dongles of one model are never guessed apart")

        suite.expect(MixerRoutingSupport.firstAvailablePriorityDeviceUID(
            orderedUIDs: [output, "BuiltInSpeakerDevice"],
            availableUIDs: Set([output, "BuiltInSpeakerDevice"]).subtracting([output, microphone]))
            == "BuiltInSpeakerDevice",
            "priority falls through a dongle whose headset is off to the next listed output")
    }
}
