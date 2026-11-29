// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

extension Notification.Name {
    /// An AirDrop send chosen from a share menu has sent or was cancelled.
    static let shelfAirDropDidFinish = Notification.Name("VorssaintShelfAirDropDidFinish")
}

/// Opens the system share sheet for shelf files, from the tile menu and from
/// the panel's own button. It holds the picker while the sheet is up, brings
/// the app forward only once a target has actually been chosen (the shelf
/// panel never activates on its own, so a share window would otherwise open
/// behind whatever is in front), and lets the picker go afterwards.
final class ShelfSharePresenter: NSObject, NSSharingServicePickerDelegate {
    private var picker: NSSharingServicePicker?
    private var completion: ((Bool) -> Void)?
    private let origin: ShelfShareOrigin

    /// `origin` says whether a send chosen here keeps the island open.
    init(origin: ShelfShareOrigin = .elsewhere) {
        self.origin = origin
        super.init()
    }

    /// `completion` reports whether a target was chosen once the sheet
    /// closes. It never runs when there was no window to show the sheet
    /// from, which the result reports as false.
    @discardableResult
    func present(for urls: [URL], from view: NSView, completion: ((Bool) -> Void)? = nil) -> Bool {
        guard view.window != nil else { return false }
        let picker = makePicker(for: urls)
        self.completion = completion
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        return true
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              didChoose service: NSSharingService?) {
        // A late answer from a menu that was already replaced must not take
        // the newer one's completion.
        guard sharingServicePicker === picker else { return }
        picker = nil
        let completion = self.completion
        self.completion = nil
        if service != nil { NSApp.activate(ignoringOtherApps: true) }
        completion?(service != nil)
    }

    /// Gives an AirDrop send chosen in the island its own delegate, so it
    /// reports when it has sent or was cancelled. Every other service, and
    /// AirDrop chosen anywhere else, keeps the system's own delegate and
    /// behaves as it did before.
    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              delegateFor sharingService: NSSharingService) -> NSSharingServiceDelegate? {
        guard Self.isAirDrop(sharingService) else { return nil }
        let send = ShelfAirDropSend(origin: origin)
        return ShelfShareSends.shared.begin(send) ? send : nil
    }

    private static func isAirDrop(_ service: NSSharingService) -> Bool {
        service.title == NSSharingService(named: .sendViaAirDrop)?.title
    }

    private func makePicker(for urls: [URL]) -> NSSharingServicePicker {
        let picker = NSSharingServicePicker(items: urls)
        picker.delegate = self
        self.picker = picker
        completion = nil
        return picker
    }
}

/// One AirDrop send's delegate. AirDrop reports through a different service
/// instance than the menu chose, so the report is matched to this send
/// rather than to the service. `ShelfShareSends` keeps it alive, since the
/// service holds it weakly and the presenter can go away with its tile.
private final class ShelfAirDropSend: ShelfShareSend, NSSharingServiceDelegate {
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish()
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish()
    }

    /// A send already forgot, because the Files page that opened it went
    /// away, ends without closing a later page.
    private func finish() {
        guard ShelfShareSends.shared.finish(self) else { return }
        NotificationCenter.default.post(name: .shelfAirDropDidFinish, object: nil)
    }
}
