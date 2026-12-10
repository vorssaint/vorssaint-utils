// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

// Select backup mode before cleanup and diagnostic arguments can act. Invalid
// backup commands must leave files, input mappings and recovery journals alone.
if let command = SettingsBackupSupport.command(in: CommandLine.arguments) {
    SettingsBackup.runCommandAndExit(command)
}

#if VORSSAINT_DEVELOPMENT
let desktopProbeArgs = CommandLine.arguments.dropFirst()
if desktopProbeArgs.first == "--test-claude-chromium-form" {
    guard desktopProbeArgs.count == 4, let pid = Int32(desktopProbeArgs[2]),
          let port = UInt16(desktopProbeArgs[3]) else { exit(2) }
    exit(ClaudeDesktopChoiceProbe.runChromium(pid: pid, port: port, mode: desktopProbeArgs[4]))
}
if desktopProbeArgs == ["--test-claude-desktop-jump"] {
    exit(ClaudeDesktopChoiceProbe.runJump())
}
if desktopProbeArgs == ["--test-claude-desktop-form"] {
    exit(ClaudeDesktopChoiceProbe.run())
}
if desktopProbeArgs == ["--probe-claude-desktop"] || desktopProbeArgs == ["--probe-claude-desktop", "--watch"] {
    exit(ClaudeDesktopSessions.probe(watch: desktopProbeArgs.last == "--watch"))
}
#endif

SuperKeyMappingGuard.runIfRequestedAndExit()
Defaults.register()
let configuredFeatureKeys = SettingsBackup.applyConfigFileAtLaunch()
NotchControlItem.keyboardLightIsSupported = { BrightnessService.keyboardLightIsSupported }
MouseAccelerationGuard.runIfRequestedAndExit()
MouseAccelerationService.recoverPendingAtLaunch()

if CommandLine.arguments.contains("--selftest") {
    SelfTest.runAndExit()
}
if CommandLine.arguments.contains("--sensors") {
    SensorDump.runAndExit()
}
if CommandLine.arguments.contains("--uninstall") {
    Uninstaller.runAndExit()
}

#if VORSSAINT_DEVELOPMENT
// A probe mode on its own would otherwise launch the whole app, and TCC kills
// that from a shell whose host app lacks a Bluetooth usage description. The
// commands above come first, so `--selftest` beside a probe mode runs the
// selftest, not the probe.
if NotchPresentationProbe.isRequested(by: CommandLine.arguments) {
    NotchPresentationProbe.runAndExit()
}
#endif

// A peer can leave while a framework is writing to its socket or pipe.
// Let the writer handle EPIPE. A caught signal resets to its default when
// a child executes another program, preserving normal shell pipelines.
signal(SIGPIPE) { _ in }

let app = NSApplication.shared
let delegate = AppDelegate()
delegate.configuredFeatureKeys = configuredFeatureKeys
app.delegate = delegate
app.run()
