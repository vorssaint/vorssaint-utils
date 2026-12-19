// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchProjectsView: View {
    let service: NotchService

    var body: some View {
        RecorderProjectList { selection in
            service.perform {
                ScreenRecorderService.shared.openProject(selection)
            }
        }
        .notchBand(trailing: {
            RecorderLibraryFolderButton()
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .frame(width: 28, height: 28)
        })
    }
}
