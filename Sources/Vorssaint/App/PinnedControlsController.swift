// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// What one pinned item has to do on screen. The controller owns the logic and
/// stays free of AppKit, so its lifecycle can be tested without a menu bar.
protocol PinnedControlPresenter: AnyObject {
    var onPrimaryClick: (() -> Void)? { get set }
    var commands: (() -> [MenuBarControlCommand])? { get set }
    var onUnpin: (() -> Void)? { get set }
    func show(title: String, state: MenuBarControlState)
    func remove()
}

/// Keeps one menu bar item per pinned control that is available right now. It
/// knows nothing about individual utilities: everything specific comes from
/// the catalog. With nothing pinned it holds no items, bindings or observers
/// beyond the ones that tell it about a new pin.
final class PinnedControlsController {
    private struct Live {
        let control: MenuBarControl
        let binding: MenuBarControlBinding
        let presenter: PinnedControlPresenter
        var title = ""
        var state: MenuBarControlState?
    }

    private let catalog: () -> MenuBarControlCatalog
    private let store: MenuBarPinStore
    private let isAvailable: (AppFeature) -> Bool
    private let makePresenter: (MenuBarControl) -> PinnedControlPresenter
    private let liveChanged: (Set<String>) -> Void
    private var live: [String: Live] = [:]
    private var cancellables = Set<AnyCancellable>()

    var liveIDs: Set<String> { Set(live.keys) }

    /// `availabilityChanges` fires after a feature was installed or uninstalled,
    /// `titleChanges` when the names have to be read again. `liveChanged` gets
    /// the controls that have an item, once each change is on screen.
    init(catalog: @autoclosure @escaping () -> MenuBarControlCatalog,
         store: MenuBarPinStore,
         isAvailable: @escaping (AppFeature) -> Bool = { $0.isAvailable },
         availabilityChanges: AnyPublisher<Void, Never>,
         titleChanges: AnyPublisher<Void, Never>,
         liveChanged: @escaping (Set<String>) -> Void = { _ in },
         makePresenter: @escaping (MenuBarControl) -> PinnedControlPresenter) {
        self.catalog = catalog
        self.store = store
        self.isAvailable = isAvailable
        self.liveChanged = liveChanged
        self.makePresenter = makePresenter
        store.$ids
            .sink { [weak self] ids in self?.reconcile(with: ids) }
            .store(in: &cancellables)
        availabilityChanges
            .sink { [weak self] in
                guard let self else { return }
                self.reconcile(with: self.store.ids)
            }
            .store(in: &cancellables)
        titleChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                // Forced: the wording around an unchanged name changes too.
                for id in Array(self.live.keys) { self.refresh(id, force: true) }
            }
            .store(in: &cancellables)
    }

    deinit {
        for item in live.values {
            item.binding.cancel()
            item.presenter.remove()
        }
    }

    private func reconcile(with ids: [String]) {
        let before = liveIDs
        for id in Array(live.keys) where !ids.contains(id) || !live[id]!.control.isAvailable(using: isAvailable) {
            remove(id)
        }
        for id in ids where live[id] == nil {
            guard let control = catalog().control(for: id), control.isAvailable(using: isAvailable),
                  let binding = catalog().makeBinding(for: control) else { continue }
            add(control, binding)
        }
        if liveIDs != before { liveChanged(liveIDs) }
    }

    private func add(_ control: MenuBarControl, _ binding: MenuBarControlBinding) {
        let id = control.id
        let presenter = makePresenter(control)
        live[id] = Live(control: control, binding: binding, presenter: presenter)
        presenter.onPrimaryClick = { [weak self] in
            // Shown at once for a service that answers right away; anything
            // slower arrives through the observation.
            self?.live[id]?.binding.perform()
            self?.refresh(id)
        }
        presenter.commands = { [weak self] in self?.live[id]?.binding.commands() ?? [] }
        presenter.onUnpin = { [weak self] in self?.store.setPinned(false, id: id) }
        refresh(id)
        binding.observe { [weak self] in self?.refresh(id) }
    }

    /// Ends the pin and nothing else: the feature's own work carries on.
    private func remove(_ id: String) {
        guard let item = live.removeValue(forKey: id) else { return }
        item.binding.cancel()
        item.presenter.onPrimaryClick = nil
        item.presenter.commands = nil
        item.presenter.onUnpin = nil
        item.presenter.remove()
    }

    private func refresh(_ id: String, force: Bool = false) {
        guard let item = live[id] else { return }
        let title = catalog().title(of: item.control)
        let state = item.binding.state()
        guard force || title != item.title || state != item.state else { return }
        live[id]?.title = title
        live[id]?.state = state
        item.presenter.show(title: title, state: state)
    }
}
