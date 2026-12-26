// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ChargeLimit {
    let options: [Int]
    let current: Int

    // Values returned by isSmartChargingCurrentlyEnabled:. Treat unknown
    // states as unavailable rather than presenting them as an off switch.
    enum Optimization: UInt {
        case off = 0, on = 1, untilTomorrow = 3
    }
    let optimization: Optimization?
    let onHold: Bool

    init?(available: [Int], current: Int,
          optimization: Optimization? = nil, onHold: Bool = false) {
        let options = Set(available.filter { (80...100).contains($0) }).sorted()
        guard options.count > 1, options.contains(current) else { return nil }
        self.options = options
        self.current = current
        self.optimization = optimization
        self.onHold = optimization == .on && onHold
    }

    /// Revalidate the choice against a fresh snapshot. Never persist a preference
    /// in Vorssaint or show a new checkmark until macOS confirms the change.
    func apply(_ value: Int, write: (UInt8) -> Bool, read: () -> ChargeLimit?) -> Bool {
        guard options.contains(value) else { return false }
        if current == value { return true }
        return write(UInt8(value)) && read()?.current == value
    }
}

/// PowerUI talks to a system service. Serialize reads and writes away from AppKit.
actor ChargeLimitService {
    static let shared = ChargeLimitService()
    private lazy var client = ChargeLimitClient()

    func snapshot() -> ChargeLimit? {
        client?.snapshot()
    }

    func setOptimization(_ mode: ChargeLimit.Optimization) -> Bool {
        guard let client, let previous = client.snapshot(), let existing = previous.optimization else { return false }
        if existing == mode { return true }
        guard client.setOptimization(mode), let result = client.snapshot() else { return false }
        return result.optimization == mode && result.current == previous.current
    }

    func select(_ value: Int) -> Bool {
        guard let client, let state = client.snapshot() else { return false }
        return state.apply(value, write: client.write, read: client.snapshot)
    }
}

/// The native manual limit is private. Resolve only the signatures we know,
/// and leave the control out if the framework or its contract changes.
private final class ChargeLimitClient {
    private typealias Allocate = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    private typealias Initialize = @convention(c) (Unmanaged<AnyObject>, Selector, NSString) -> Unmanaged<AnyObject>?
    private typealias Supported = @convention(c) (AnyObject, Selector) -> Bool
    private typealias ErrorOut = AutoreleasingUnsafeMutablePointer<NSError?>
    private typealias Options = @convention(c) (AnyObject, Selector, ErrorOut) -> Unmanaged<AnyObject>?
    private typealias Read = @convention(c) (AnyObject, Selector, ErrorOut) -> UInt8
    private typealias Write = @convention(c) (AnyObject, Selector, UInt8, ErrorOut) -> Bool

    private typealias Mode = @convention(c) (AnyObject, Selector, ErrorOut) -> UInt
    private typealias Operation = @convention(c) (AnyObject, Selector, ErrorOut) -> Bool
    private let modeSelector = NSSelectorFromString("isSmartChargingCurrentlyEnabled:")
    private let holdSelector = NSSelectorFromString("isOBCEngaged:")
    private let mode: Mode?
    private let hold: Operation?
    private let actions: [ChargeLimit.Optimization: (Selector, Operation)]

    private let object: AnyObject
    private let options: Options
    private let getLimit: Read
    private let setLimit: Write
    private let list = NSSelectorFromString("availableChargeLimitsWithError:")
    private let get = NSSelectorFromString("getMCLLimitWithError:")
    private let set = NSSelectorFromString("setMCLLimit:error:")

    init?() {
        guard #available(macOS 26.4, *),
              let framework = Bundle(path: "/System/Library/PrivateFrameworks/PowerUI.framework"),
              framework.load(),
              let cls = NSClassFromString("PowerUISmartChargeClient") else { return nil }

        func method<T>(_ selector: Selector, _ encoding: String, _ type: T.Type) -> T? {
            guard let method = class_getInstanceMethod(cls, selector),
                  let signature = method_getTypeEncoding(method),
                  String(cString: signature) == encoding else { return nil }
            return unsafeBitCast(method_getImplementation(method), to: type)
        }

        let alloc = NSSelectorFromString("alloc")
        let initialize = NSSelectorFromString("initWithClientName:")
        let supports = NSSelectorFromString("isMCLSupported")
        guard let allocation = class_getClassMethod(cls, alloc),
              let create = method(initialize, "@24@0:8@16", Initialize.self),
              let supported = method(supports, "B16@0:8", Supported.self),
              let options = method(list, "@24@0:8^@16", Options.self),
              let read = method(get, "C24@0:8^@16", Read.self),
              let write = method(set, "B28@0:8C16^@20", Write.self) else { return nil }

        // initWithClientName: consumes the +1 from alloc and returns a +1.
        let allocate = unsafeBitCast(method_getImplementation(allocation), to: Allocate.self)
        guard let instance = allocate(cls, alloc),
              let object = create(instance, initialize, "Vorssaint")?.takeRetainedValue(),
              supported(object, supports) else { return nil }
        // This interface is optional. Losing it must not break manual limits.
        mode = method(modeSelector, "Q24@0:8^@16", Mode.self)
        hold = method(holdSelector, "B24@0:8^@16", Operation.self)
        let names: [ChargeLimit.Optimization: String] = [
            .on: "enableSmartCharging:", .off: "disableSmartCharging:",
            .untilTomorrow: "temporarilyDisableSmartCharging:"
        ]
        actions = names.compactMapValues { name in
            let selector = NSSelectorFromString(name)
            return method(selector, "B24@0:8^@16", Operation.self).map { (selector, $0) }
        }
        self.object = object
        self.options = options
        self.getLimit = read
        self.setLimit = write
    }

    func snapshot() -> ChargeLimit? {
        var error: NSError?
        guard let values = options(object, list, &error)?.takeUnretainedValue() as? [Int],
              error == nil else { return nil }
        let current = getLimit(object, get, &error)
        guard error == nil else { return nil }
        let optimization = readOptimization()
        let paused = optimization == .on && hold?(object, holdSelector, &error) == true && error == nil
        return ChargeLimit(available: values, current: Int(current), optimization: optimization, onHold: paused)
    }

    private func readOptimization() -> ChargeLimit.Optimization? {
        var error: NSError?
        guard actions.count == 3, let raw = mode?(object, modeSelector, &error), error == nil else { return nil }
        return ChargeLimit.Optimization(rawValue: raw)
    }

    func setOptimization(_ value: ChargeLimit.Optimization) -> Bool {
        guard let (selector, action) = actions[value] else { return false }
        var error: NSError?
        return action(object, selector, &error) && error == nil
    }

    func write(_ value: UInt8) -> Bool {
        var error: NSError?
        return setLimit(object, set, value, &error) && error == nil
    }
}
