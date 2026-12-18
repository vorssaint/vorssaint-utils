// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Adapted from Hidden Bar (https://github.com/consolelabs/hidden), MIT License:
// Copyright (c) 2019 Dwarves Foundation
// Copyright (c) 2026 Console Labs
// See Resources/LICENSE-HiddenBar.txt for license details.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns YES if macOS 27's private MenuBarClientCore framework and its
/// assessment-mode visibility classes/selectors resolve at runtime.
BOOL VSMenuBarNativeHideIsAvailable(void);

/// Keeps only the specified system items and bundle identifiers visible in the
/// menu bar; macOS hides all other status items and reflows the bar.
/// Completion is invoked on the main queue with an opaque assertion handle
/// (hiding lasts until invalidated or the process exits) or an error.
void VSMenuBarNativeHideActivate(NSArray<NSNumber *> *allowedSystemItems,
                                 NSArray<NSString *> *allowedBundleIdentifiers,
                                 void (^completion)(id _Nullable assertion, NSError * _Nullable error));

/// Releases a held visibility assertion, restoring all hidden menu bar items.
void VSMenuBarNativeHideInvalidate(id assertion);

NS_ASSUME_NONNULL_END
