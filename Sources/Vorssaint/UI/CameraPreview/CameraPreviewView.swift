// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import SwiftUI

/// The floating mirror: the live camera image with a camera picker that
/// appears on hover when more than one camera is around, and a shutter while
/// photos are on. Esc, a click anywhere else or switching to the meeting app
/// closes it.
struct CameraPreviewView: View {
    var size = CGSize(width: 320, height: 240)
    /// The picker over the image on hover. The island turns it off: its top
    /// row holds the picker and the stop button, clear of the image.
    var showsCameraMenu = true
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = CameraPreviewService.shared
    @AppStorage(DefaultsKey.cameraPreviewPhotosEnabled) private var photosEnabled = false
    @State private var hovering = false
    @State private var shots = 0

    private var strings: CameraPreviewFeatureStrings {
        FeatureStrings.cameraPreview(l10n.language)
    }

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: CameraPreviewLayout.cornerRadius, style: .continuous)
        return ZStack {
            Color.black
            content
        }
        .frame(width: size.width, height: size.height)
        // The shutter's flash, the moment a photo is taken.
        .keyframeAnimator(initialValue: 0.0, trigger: shots) { view, flash in
            view.overlay(Color.white.opacity(flash).allowsHitTesting(false))
        } keyframes: { _ in
            LinearKeyframe(0.6, duration: 0.04)
            CubicKeyframe(0, duration: 0.3)
        }
        .overlay(alignment: .top) { photoNotice }
        .overlay(alignment: .bottom) { controls }
        .animation(.easeInOut(duration: 0.15), value: hovering)
        .animation(.easeInOut(duration: 0.15), value: service.photoMessage)
        .clipShape(outline)
        .overlay(outline.strokeBorder(Color.white.opacity(0.14), lineWidth: CameraPreviewLayout.borderWidth))
        // The surface is always black, so the controls (spinner, menu,
        // buttons) must draw for a dark background in either system look.
        .environment(\.colorScheme, .dark)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var content: some View {
        switch service.state {
        case .running:
            if let session = service.session {
                let video = CameraPreviewLayout.videoSize(in: size)
                CameraLayerView(session: session)
                    .frame(width: video.width, height: video.height)
            }
        case .idle, .waitingPermission, .starting:
            ProgressView()
                .controlSize(.small)
                .tint(.white)
        case .denied:
            statusMessage(icon: "video.slash", text: strings.deniedMessage) {
                Button(l10n.s.permissionOpenSettings) {
                    Permissions.shared.openCameraSettings()
                }
                .controlSize(.small)
            }
        case .unavailable:
            statusMessage(icon: "video.slash", text: FeatureStrings.notchActivities(l10n.language).cameraUnavailable) {
                Button(FeatureStrings.notchActivities(l10n.language).startCamera, action: service.retryCapture)
                    .controlSize(.small)
            }
        case .noCamera:
            statusMessage(icon: "web.camera", text: strings.noCameraMessage) { EmptyView() }
        }
    }

    private var showsMenu: Bool {
        showsCameraMenu && hovering && service.state == .running && service.session != nil
            && service.devices.count > 1
    }

    private var showsShutter: Bool {
        photosEnabled && service.takesPhotos && service.state == .running && service.session != nil
    }

    @ViewBuilder
    private var controls: some View {
        if showsShutter {
            // The shutter keeps the middle and the picker the side it leaves.
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    if showsMenu { cameraPicker }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                Button(strings.takePhoto) {
                    shots += 1
                    service.takePhoto()
                }
                .buttonStyle(CameraShutterButtonStyle())
                .disabled(service.takingPhoto)
                .help(strings.takePhoto)
                .accessibilityLabel(strings.takePhoto)
                Spacer(minLength: 0)
                    .frame(maxWidth: .infinity)
            }
            .padding([.horizontal, .bottom], 10)
        } else if showsMenu {
            cameraPicker
                .padding([.horizontal, .bottom], 10)
        }
    }

    private var cameraPicker: some View {
        // A camera name too long for the room it has leaves the picker its
        // icon, so it is never cut off at the image's edges.
        ViewThatFits(in: .horizontal) {
            cameraMenu(showsName: true)
            cameraMenu(showsName: false)
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var photoNotice: some View {
        if let message = service.photoMessage {
            Text(message)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(10)
                .transition(.opacity)
        }
    }

    private func cameraMenu(showsName: Bool) -> some View {
        Menu {
            ForEach(service.devices, id: \.uniqueID) { device in
                Button {
                    service.selectCamera(device)
                } label: {
                    if device.uniqueID == service.selectedDeviceID {
                        Label(device.localizedName, systemImage: "checkmark")
                    } else {
                        Text(device.localizedName)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "web.camera")
                    .font(.system(size: 10, weight: .semibold))
                if showsName {
                    Text(currentCameraName)
                        .font(.caption)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.white)
        .background(.black.opacity(0.55), in: Capsule())
        .accessibilityLabel(strings.cameraMenuLabel)
    }

    private var currentCameraName: String {
        service.devices.first { $0.uniqueID == service.selectedDeviceID }?.localizedName
            ?? strings.cameraMenuLabel
    }

    private func statusMessage<Extra: View>(icon: String,
                                            text: String,
                                            @ViewBuilder extra: () -> Extra) -> some View {
        let message = VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.white.opacity(0.55))
            Text(text)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            extra()
        }
        .padding(.horizontal, 28)
        return ViewThatFits(in: .vertical) {
            message
            ScrollView { message.frame(maxWidth: .infinity) }
        }
    }
}

/// A camera's shutter: a white ring around a white disc that sinks while pressed.
private struct CameraShutterButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().strokeBorder(.white, lineWidth: 3)
            Circle().fill(.white)
                .padding(6)
                .scaleEffect(configuration.isPressed ? 0.86 : 1)
        }
        .frame(width: 38, height: 38)
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(Circle())
        .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Hosts the AVCaptureVideoPreviewLayer. The mirror flip lives on the layer's
/// connection, which only exists once the session has its input, so it is
/// (re)applied on every update.
private struct CameraLayerView: NSViewRepresentable {
    let session: AVCaptureSession

    final class LayerHostView: NSView {
        let previewLayer: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            wantsLayer = true
            // Fit the frame delivered by the current camera as the island or input changes.
            previewLayer.videoGravity = .resizeAspect
            layer = previewLayer
            applyMirroring()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        /// A mirror shows what a mirror would: the image flipped, on every
        /// camera, the same thing Photo Booth does.
        func applyMirroring() {
            guard let connection = previewLayer.connection,
                  connection.isVideoMirroringSupported
            else { return }
            if connection.automaticallyAdjustsVideoMirroring {
                connection.automaticallyAdjustsVideoMirroring = false
            }
            if !connection.isVideoMirrored {
                connection.isVideoMirrored = true
            }
        }
    }

    func makeNSView(context: Context) -> LayerHostView {
        LayerHostView(session: session)
    }

    func updateNSView(_ view: LayerHostView, context: Context) {
        if view.previewLayer.session !== session {
            view.previewLayer.session = session
        }
        view.applyMirroring()
    }
}
