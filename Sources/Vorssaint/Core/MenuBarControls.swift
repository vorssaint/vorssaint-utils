// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// A control that can have a menu bar item of its own. Metadata only: it
/// holds no view, no service and no closure, so describing a control never
/// brings its feature to life.
struct MenuBarControl: Hashable, Identifiable {
    enum Kind: Hashable {
        /// Runs once and has no lasting state.
        case action
        /// Has an on and off state its service confirms.
        case toggle
    }

    /// Where a list of controls puts it.
    enum Group: Hashable {
        case button, panelTab, tool
        /// The one switch of a feature that has nothing else to press.
        case featureSwitch
    }

    /// Saved in the user's preferences and shared with the Command Bar row
    /// for the same control, so it can never be renamed.
    let id: String
    let feature: AppFeature
    let kind: Kind
    /// Shown in lists; the live item takes its symbol from `MenuBarControlState`.
    let symbolName: String
    /// A bundled template image to list instead of the symbol.
    var imageName: String?
    var group = Group.button
    /// Features that keep the control useful without `feature`.
    var alternatives: [AppFeature] = []
    /// False for a collection of other features, where installing one of them
    /// would be an arbitrary pick.
    var offersInstall = true

    func isAvailable(using isAvailable: (AppFeature) -> Bool = { $0.isAvailable }) -> Bool {
        isAvailable(feature) || alternatives.contains(where: isAvailable)
    }
}

/// What a pinned item shows right now, as confirmed by the feature's service.
struct MenuBarControlState: Equatable {
    enum Value: Equatable {
        /// An action, which is neither on nor off.
        case none
        case off, on
        /// The service cannot tell, for instance after a partial failure.
        case unknown
    }

    var value: Value
    var symbolName: String
    /// A bundled template image to show instead of the symbol, which stays the
    /// fallback for a bundle without it.
    var imageName: String?
    /// Set when on and off share one symbol, so the difference still shows
    /// without relying on color.
    var isDimmed = false
    /// Replaces the plain "On" or "Off" wording.
    var detail: String?
    /// Why the control is not doing what it was asked.
    var problem: String?
}

/// One row of a pinned item's secondary menu.
struct MenuBarControlCommand {
    let title: String
    var isChecked = false
    /// Nil for a row that only explains something.
    let run: (() -> Void)?
}

/// The live half of a pin: it reads and drives the service the feature already
/// uses. It exists only while the control is pinned and available.
final class MenuBarControlBinding {
    let state: () -> MenuBarControlState
    let perform: () -> Void
    /// Built each time the menu opens, never kept.
    let commands: () -> [MenuBarControlCommand]
    private let changes: AnyPublisher<Void, Never>
    private var observation: AnyCancellable?

    init(changes: AnyPublisher<Void, Never>,
         state: @escaping () -> MenuBarControlState,
         perform: @escaping () -> Void,
         commands: @escaping () -> [MenuBarControlCommand] = { [] }) {
        self.changes = changes
        self.state = state
        self.perform = perform
        self.commands = commands
    }

    /// Published properties announce a change before it lands, so the handler
    /// runs on the next turn of the main queue and reads the settled value.
    func observe(_ handler: @escaping () -> Void) {
        observation = changes
            .receive(on: DispatchQueue.main)
            .sink { handler() }
    }

    func cancel() {
        observation = nil
    }
}

/// One adapter per kind of control. `controls` and `title` must not touch the
/// service; only `makeBinding` may.
protocol MenuBarControlProvider {
    var controls: [MenuBarControl] { get }
    func title(of control: MenuBarControl) -> String
    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding
}

/// Every control that can be pinned, looked up by its stable id.
final class MenuBarControlCatalog {
    let controls: [MenuBarControl]
    private let entries: [String: (control: MenuBarControl, provider: MenuBarControlProvider)]

    init(providers: [MenuBarControlProvider]) {
        var controls: [MenuBarControl] = []
        var entries: [String: (control: MenuBarControl, provider: MenuBarControlProvider)] = [:]
        for provider in providers {
            for control in provider.controls where entries[control.id] == nil {
                entries[control.id] = (control, provider)
                controls.append(control)
            }
        }
        self.controls = controls
        self.entries = entries
    }

    func control(for id: String) -> MenuBarControl? { entries[id]?.control }

    func title(of control: MenuBarControl) -> String {
        entries[control.id]?.provider.title(of: control) ?? ""
    }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding? {
        entries[control.id]?.provider.makeBinding(for: control)
    }
}

/// The saved list of pins: `{version, pins: [{id, ...}]}`. Each pin is a
/// dictionary so later options have somewhere to go, and fields or ids this
/// version does not know are kept as they are.
struct MenuBarPinList {
    static let version = 1
    private static let versionKey = "version"
    private static let pinsKey = "pins"
    private static let idKey = "id"

    private var savedVersion = Self.version
    private var entries: [[String: Any]] = []

    init() {}

    init(stored: Any?) {
        guard let stored = stored as? [String: Any],
              let entries = stored[Self.pinsKey] as? [Any] else { return }
        savedVersion = max(stored[Self.versionKey] as? Int ?? Self.version, Self.version)
        var seen = Set<String>()
        self.entries = entries.compactMap { $0 as? [String: Any] }.filter { entry in
            guard let id = entry[Self.idKey] as? String, !id.isEmpty else { return false }
            return seen.insert(id).inserted
        }
    }

    var ids: [String] { entries.compactMap { $0[Self.idKey] as? String } }

    /// Nil once nothing is pinned, so an unused feature leaves no preference.
    var stored: [String: Any]? {
        entries.isEmpty ? nil : [Self.versionKey: savedVersion, Self.pinsKey: entries]
    }

    mutating func setPinned(_ pinned: Bool, id: String) {
        if !pinned {
            entries.removeAll { $0[Self.idKey] as? String == id }
        } else if !ids.contains(id) {
            entries.append([Self.idKey: id])
        }
    }
}

/// The one source of truth for what is pinned; every menu and the menu bar
/// itself read it. A pin whose feature is uninstalled stays here, dormant.
final class MenuBarPinStore: ObservableObject {
    static let shared = MenuBarPinStore(defaults: .standard)

    @Published private(set) var ids: [String]
    private var list: MenuBarPinList
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        list = MenuBarPinList(stored: defaults.object(forKey: DefaultsKey.menuBarPinnedControls))
        ids = list.ids
    }

    func isPinned(_ id: String) -> Bool { ids.contains(id) }

    func setPinned(_ pinned: Bool, id: String) {
        guard isPinned(id) != pinned else { return }
        list.setPinned(pinned, id: id)
        if let stored = list.stored {
            defaults.set(stored, forKey: DefaultsKey.menuBarPinnedControls)
        } else {
            defaults.removeObject(forKey: DefaultsKey.menuBarPinnedControls)
        }
        ids = list.ids
    }
}
