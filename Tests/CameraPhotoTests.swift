// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Photos from the camera mirror: off until turned on, saved in the chosen
/// folder or on the Desktop, under a dated name no file has taken.
enum CameraPhotoTests {
    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.camera-photos"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(true, forKey: AppFeature.cameraPreview.availabilityKey)
        suite.expect(Defaults.registeredDefaults[DefaultsKey.cameraPreviewPhotosEnabled] as? Bool == false
               && !CameraPhotoSupport.isEnabled(in: defaults),
               "the camera mirror takes no photos until they are turned on")
        defaults.set(true, forKey: DefaultsKey.cameraPreviewPhotosEnabled)
        suite.expect(CameraPhotoSupport.isEnabled(in: defaults), "turning photos on brings the shutter")
        defaults.set(false, forKey: AppFeature.cameraPreview.availabilityKey)
        suite.expect(!CameraPhotoSupport.isEnabled(in: defaults), "a removed camera mirror takes no photos")
        let exported = SettingsBackupSupport.exportKeys()
        suite.expect(exported.contains(DefaultsKey.cameraPreviewPhotosEnabled)
               && !exported.contains(DefaultsKey.cameraPreviewPhotoFolder),
               "the photo switch travels in backups, while the folder stays with its Mac")

        let manager = FileManager.default
        let desktop = manager.urls(for: .desktopDirectory, in: .userDomainMask).first!
        let folder = manager.temporaryDirectory
            .appendingPathComponent("camera-photos-\(UUID().uuidString)", isDirectory: true)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("note.txt")
        manager.createFile(atPath: file.path, contents: Data())
        suite.expect(CameraPhotoSupport.folder(stored: folder.path).path == folder.path,
               "photos land in the chosen folder")
        suite.expect(CameraPhotoSupport.folder(stored: "") == desktop
               && CameraPhotoSupport.folder(stored: folder.appendingPathComponent("gone").path) == desktop
               && CameraPhotoSupport.folder(stored: file.path) == desktop,
               "without a folder, or with one that is gone or is a file, photos land on the Desktop")

        let date = Date(timeIntervalSince1970: 1_752_486_065)
        let first = CameraPhotoSupport.destination(in: folder, prefix: "Photo", date: date,
                                                   fileExtension: "jpg") { _ in false }
        let next = CameraPhotoSupport.destination(in: folder, prefix: "Photo", date: date,
                                                  fileExtension: "jpg") { $0 == first }
        suite.expect(first.deletingLastPathComponent().path == folder.path
               && first.lastPathComponent.hasPrefix("Photo 20") && first.pathExtension == "jpg"
               && next.lastPathComponent == first.deletingPathExtension().lastPathComponent + " 2.jpg",
               "a photo gets a dated jpg name and never one already taken")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.cameraPreview(language)
            suite.expect(strings.photoSavedFormat.components(separatedBy: "%@").count == 2
                   && ![strings.takePhoto, strings.photosToggle, strings.photosCaption, strings.photoFailed,
                        strings.photoFileNamePrefix].contains(where: \.isEmpty),
                   "\(language) words every photo string, with the folder once in its saved message")
        }
    }
}
