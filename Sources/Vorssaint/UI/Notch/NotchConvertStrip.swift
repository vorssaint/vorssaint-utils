// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A conversion in the background, drawn in the wings beside the camera like a
/// download: the mark and the file's name on one side, the batch's progress
/// and percentage on the other. Opening it shows the Files page the job runs on.
struct NotchConvertStrip: View {
    @ObservedObject var service: NotchService
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var progress = ConvertProgress.shared
    @ObservedObject private var l10n = L10n.shared

    private var geometry: NotchGeometry { displayGeometry ?? service.compactActivityGeometry }
    private var iconSize: CGFloat {
        min(17, geometry.compactActivityContentHeight - NotchLayout.compactEdgeGap * 2)
    }
    private var iconInset: CGFloat {
        geometry.compactActivityEdgeInset(boxHeight: iconSize, radius: iconSize / 2)
    }

    var body: some View {
        Button { service.openActivity(.files) } label: {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    if geometry.compactActivityWingWidth >= 40 {
                        Image(systemName: NotchCompactActivity.convert.symbol).font(.system(size: iconSize * 0.9))
                        Text(progress.name).font(.system(size: 11, weight: .medium))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                .padding(.leading, geometry.compactActivityWingWidth >= 40 ? iconInset : 0)
                .padding(.trailing, 4)
                .frame(width: geometry.compactActivityWingWidth, alignment: .leading).clipped()
                Color.clear.frame(width: geometry.compactActivityCameraGap)
                HStack(spacing: 6) {
                    if let fraction = progress.fraction {
                        NotchMeter(value: fraction, height: 4).padding(.leading, 4)
                        Text(fraction, format: NotchDownloadSupport.percentFormat(l10n.language))
                            .font(.system(size: NotchDownloadSupport.percentSize, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(NotchDownloadSupport.percentMinimumScale)
                            .layoutPriority(1)
                    } else {
                        Spacer(minLength: 0)
                        ProgressView().controlSize(.mini)
                    }
                }
                .padding(.trailing, NotchDownloadSupport.percentInset(in: geometry))
                .frame(width: geometry.compactActivityWingWidth, alignment: .trailing).clipped()
            }
            .frame(height: geometry.compactActivityContentHeight)
            .padding(.horizontal, geometry.compactActivityHorizontalPadding)
            .padding(.top, geometry.compactActivityTopPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(progress.name)
        .accessibilityValue(progress.fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }
}
