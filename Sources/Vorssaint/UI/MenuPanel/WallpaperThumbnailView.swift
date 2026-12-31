// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct WallpaperThumbnailView: View {
    static let cellHeight: CGFloat = 56
    static let cornerRadius: CGFloat = 8

    let image: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)
        shape
            .fill(Color.secondary.opacity(0.15))
            .frame(maxWidth: .infinity)
            .frame(height: Self.cellHeight)
            // The cell owns its size; an aspect-fill image must not widen it.
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(shape)
    }
}
