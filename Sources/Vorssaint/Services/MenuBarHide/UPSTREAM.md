Adapted menu bar hiding primitives from Hidden Bar.

Source: https://github.com/consolelabs/hidden
Revision: 6e699589cccbbaed4db73fd24451492f71de01cc
License: MIT (see Resources/LICENSE-HiddenBar.txt).

Adapted components:
- `Sources/MenuBarNativeHide`: Objective-C runtime bridge to macOS 27's
  `MenuBarClientCore.framework` (`MBAssessmentModeConfiguration` /
  `MBAssessmentModeAssertion`).
- `MenuBarHideInventory.swift`: concurrent `AXExtrasMenuBar` status-item
  enumeration across running applications.
- `MenuBarHideCaptureMonitor.swift`: CoreAudio process-input and CoreMediaIO
  camera activity listeners for expanding hidden items when capture starts.
- `MenuBarHideSupport.swift`: multi-display status-item boundary projection and
  separator-length bounds for macOS 26 and earlier.
