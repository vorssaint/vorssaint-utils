// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// A time-based one-time code (RFC 6238), read from the key a site shows
/// when two-factor sign-in is set up, or from its `otpauth://totp` link.
struct OneTimeCode: Equatable {
    enum Algorithm: String {
        case sha1 = "SHA1", sha256 = "SHA256", sha512 = "SHA512"
    }

    let secret: Data
    var digits = 6
    var period = 30
    var algorithm = Algorithm.sha1

    static let maximumTextLength = 2_048
    /// Shorter than any real service hands out, so a half-pasted key is refused.
    static let minimumSecretLength = 10

    /// Nil for anything that would show codes a site would turn down,
    /// counter-based (`hotp`) links included.
    static func parse(_ text: String) -> OneTimeCode? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maximumTextLength else { return nil }
        guard text.lowercased().hasPrefix("otpauth:") else {
            return decodeBase32(text).map { OneTimeCode(secret: $0) }
        }
        guard let link = URLComponents(string: text), link.host?.lowercased() == "totp" else { return nil }
        var values: [String: String] = [:]
        for item in link.queryItems ?? [] { values[item.name.lowercased()] = item.value }
        guard let secret = values["secret"].flatMap(decodeBase32),
              let digits = Int(values["digits"] ?? "6"), (6...8).contains(digits),
              let period = Int(values["period"] ?? "30"), (1...300).contains(period),
              let algorithm = Algorithm(rawValue: (values["algorithm"] ?? "SHA1").uppercased()) else { return nil }
        return OneTimeCode(secret: secret, digits: digits, period: period, algorithm: algorithm)
    }

    /// Base32 as sites print it: any case, grouped with spaces or dashes,
    /// with or without padding.
    static func decodeBase32(_ text: String) -> Data? {
        var buffer = 0, bits = 0
        var bytes = Data()
        for character in text.uppercased() where !character.isWhitespace && character != "-" && character != "=" {
            guard let ascii = character.asciiValue else { return nil }
            let value: Int
            switch ascii {
            case 65...90: value = Int(ascii) - 65
            case 50...55: value = Int(ascii) - 24
            default: return nil
            }
            buffer = (buffer << 5 | value) & 0xFFF
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8(truncatingIfNeeded: buffer >> bits))
            }
        }
        return bytes.count >= minimumSecretLength ? bytes : nil
    }

    func code(at date: Date = Date()) -> String {
        var counter = UInt64(max(0, date.timeIntervalSince1970) / Double(period)).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let key = SymmetricKey(data: secret)
        let mac: [UInt8]
        switch algorithm {
        case .sha1: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: mac = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(mac[mac.count - 1] & 0x0F)
        let number = mac[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) } & 0x7FFF_FFFF
        let modulus = (0..<digits).reduce(UInt32(1)) { result, _ in result * 10 }
        let value = String(number % modulus)
        return String(repeating: "0", count: max(0, digits - value.count)) + value
    }

    /// Whole seconds the code at `date` is still good for.
    func secondsLeft(at date: Date = Date()) -> Int {
        period - Int(max(0, date.timeIntervalSince1970)) % period
    }
}
