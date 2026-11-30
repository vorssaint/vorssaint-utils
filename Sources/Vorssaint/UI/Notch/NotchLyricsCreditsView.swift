// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchLyricsCreditsView: View {
    let credits: [NotchLyricCredit]
    var sourceLabel = "Lyrics from %@"
    var submittedLabel = "Submitted by %@"
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(credits.enumerated()), id: \.offset) { _, credit in
                Link(String(format: credit.role == .source ? sourceLabel : submittedLabel, credit.name), destination: credit.url)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
        }
    }
}
