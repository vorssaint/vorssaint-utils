// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
#if VORSSAINT_DEVELOPMENT
import Security
import CryptoKit
#endif

enum FanControlIdentifiers {
    static let teamID = "3D485NHW29"

    #if VORSSAINT_DEVELOPMENT
    static let appBundleID = "com.vorssaint.utils.dev"
    #else
    static let appBundleID = "com.vorssaint.utils"
    #endif

    static let helperID = "\(appBundleID).fan-control"
    static let plistName = "\(helperID).plist"

    static var appCodeRequirement: String {
        #if VORSSAINT_DEVELOPMENT
        guard let hash = self.currentLeafCertificateSHA1() else {
            return "identifier \"\(appBundleID)\" and certificate leaf = H\"0000000000000000000000000000000000000000\""
        }
        return "identifier \"\(appBundleID)\" and certificate leaf = H\"\(hash)\""
        #else
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\" and identifier \"\(appBundleID)\""
        #endif
    }

    static var helperCodeRequirement: String {
        #if VORSSAINT_DEVELOPMENT
        guard let hash = self.currentLeafCertificateSHA1() else {
            return "identifier \"\(helperID)\" and certificate leaf = H\"0000000000000000000000000000000000000000\""
        }
        return "identifier \"\(helperID)\" and certificate leaf = H\"\(hash)\""
        #else
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\" and identifier \"\(helperID)\""
        #endif
    }

    #if VORSSAINT_DEVELOPMENT
    private static func currentLeafCertificateSHA1() -> String? {
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess,
              let selfCode = dynamicCode else {
            return nil
        }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess,
              let staticSelfCode = staticCode else {
            return nil
        }

        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(staticSelfCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any] else {
            return nil
        }

        guard let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first else {
            return nil
        }

        let data = SecCertificateCopyData(leaf) as Data
        let digest = Insecure.SHA1.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
    #endif
}

@objc protocol FanControlXPCProtocol {
    func status(withReply reply: @escaping (Data) -> Void)
    func startMaximumCooling(withReply reply: @escaping (Data) -> Void)
    func applyConfiguration(_ configuration: Data, withReply reply: @escaping (Data) -> Void)
    func heartbeat(withReply reply: @escaping (Data) -> Void)
    func restoreAutomatic(withReply reply: @escaping (Data) -> Void)
    func restoreOwnedControl(withReply reply: @escaping (Data) -> Void)
    func prepareForUnregister(withReply reply: @escaping (Data) -> Void)
}

enum FanControlIPC {
    // Older helpers must reject this request instead of ignoring the threshold
    // and applying a continuous curve. Ordinary Apply requests keep their shape.
    private struct ThresholdCurveRequest: Codable {
        let thresholdCurve: FanControlConfiguration
    }

    // Helpers that use the fixed handoff delta must reject a custom delta.
    private struct CustomHandoffCurveRequest: Codable {
        let curveWithCustomHandoff: FanControlConfiguration
    }

    static func encode(_ response: FanControlResponse) -> Data {
        // Every value in this closed response model is JSON encodable. Keeping
        // one deterministic fallback avoids ever violating the XPC reply shape.
        (try? JSONEncoder().encode(response))
            ?? Data(#"{"succeeded":false,"snapshot":{"fans":[],"isCooling":false},"error":"controlFailed"}"#.utf8)
    }

    static func decode(_ data: Data) -> FanControlResponse? {
        try? JSONDecoder().decode(FanControlResponse.self, from: data)
    }

    static func encode(_ configuration: FanControlConfiguration) -> Data? {
        let encoder = JSONEncoder()
        if configuration.handoffDelta != nil {
            return try? encoder.encode(CustomHandoffCurveRequest(curveWithCustomHandoff: configuration))
        }
        if configuration.activationTemperature != nil {
            return try? encoder.encode(ThresholdCurveRequest(thresholdCurve: configuration))
        }
        return try? encoder.encode(configuration)
    }

    static func decodeConfiguration(_ data: Data) -> FanControlConfiguration? {
        let decoder = JSONDecoder()
        let configuration = (try? decoder.decode(FanControlConfiguration.self, from: data))
            ?? (try? decoder.decode(ThresholdCurveRequest.self, from: data))?.thresholdCurve
            ?? (try? decoder.decode(CustomHandoffCurveRequest.self, from: data))?.curveWithCustomHandoff
        guard let configuration,
              FanControlPolicy.validConfiguration(configuration) else { return nil }
        return configuration
    }
}
