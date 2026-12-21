# Latch

A macOS menu bar app that locks your Mac or starts its screen saver when your Apple Watch moves away.

Choose **Lock Screen** or **Start Screen Saver** under **When I walk away** in Settings, or **Do Nothing** to only preview when Latch would act. Do Nothing is the default. The menu bar menu can turn your last choice on or off, and your choice survives relaunch. Latch requires a fresh nearby signal before arming and waits for confirmation of the selected action.

Screen saver mode starts your macOS screen saver. Your macOS Lock Screen settings control when a password is required. Monitoring pauses while the saver runs. Dismissing it requires a fresh nearby Watch reading before Latch can act again. Changing the selected action also discards earlier readings.

Requires macOS 26+, Xcode with Swift 6.2+, and Python 3.11+. Sparkle 2.9.5 is pinned in Package.resolved.

## Build and run

```sh
./scripts/test.sh
./scripts/build.sh --universal
open build/Latch.app
```

If you also have Latch installed, add `--sign` to use your Developer ID certificate, as releases do. macOS records an unsigned build's menu bar icon by its file path, and the installed copy's icon can then stay hidden.

Settings opens at launch only until you select a Watch, or when Latch has a problem to report. Otherwise, open it from the latch icon in the menu bar. Click Scan, grant Bluetooth access, and select your Watch by comparing its signal as you move it. Device names are hints, not proof of ownership. Use the same Apple Account on the Mac and Watch; stable identity remains a hardware acceptance requirement.

### Guided calibration

1. Sit at your laptop wearing the selected Watch and wait for a fresh signal.
2. Under **Find your walk-away setting**, click **Record my desk signal** and stay seated for ten seconds.
3. Click **Start walk-away test**. Walk to the spot where you want the selected action to run, stay for fifteen seconds, then return. You do not need to watch the screen while away.
4. Click **I’m back — review my test** within two minutes. Latch compares the desk signal with a sustained weaker part of the walk and suggests a threshold.
5. Click **Use this setting** to save it. Your existing delays remain unchanged.
6. Repeat your walk to check the setting. Your walk-away action runs for real unless **When I walk away** is set to **Do Nothing**. In that case, the in-app **Action previews** list shows whether and when Latch would have run the selected action. The signal chart shows your saved threshold and preview event markers.

Unstable, missing, or overlapping readings produce a retry explanation without applying a recommendation. Pausing, changing the Watch or settings, locking, or sleeping interrupts calibration. Adjust the threshold under **Walk-away signal level** and click **Save signal level**. The saved level persists between launches without changing your delays. Delays, passive mode, and the manual action button are under **Advanced settings**. Your walk-away action is paused while you record your desk signal and walk, then resumes by itself. If you do not start the walk within two minutes, the test ends.

Latch acts when any of these happens after it arms:

- The signal stays below your level for the weak signal delay, 5 seconds by default.
- The signal was already below your level when it stopped, and has been silent for 8 seconds.
- The signal has been silent for the missing signal delay, 30 seconds by default.

Typing or using the mouse holds off the first two until you have stopped for as long as the delay. The third always runs, so someone else using your Mac cannot keep it unlocked once your Watch is out of range. Latch asks macOS how long ago the last input was. It never sees what you type, and needs no extra permission.

Passive mode listens for advertisements instead of maintaining a connection. Use it to compare radio reliability or investigate interference with headphones, keyboards, mice, or Personal Hotspot. Missing signals after monitoring is armed trigger the selected action, or a preview when set to Do Nothing, even if Bluetooth turns off. Pause suspends observation; resume, unlock, and wake require a fresh nearby reading.

Use **Lock Now** or **Start Screen Saver Now** in the menu bar or advanced settings to run the selected action immediately. The last event and logs show whether it was confirmed. If an action fails, the menu bar icon becomes a warning triangle until one succeeds or the Mac locks. Monitoring resumes when your Watch is nearby again. No password is stored and Latch never unlocks the Mac. Launch at login is optional; put the signed app in a stable location first.

## Diagnostics

Reveal Diagnostic Logs opens `~/Library/Application Support/Unlocker/`. It contains:

- `configuration.json`: selected Core Bluetooth UUID, device name, calibration, and walk-away action.
- `diagnostics.jsonl`: timestamped selected-device samples, sample gaps, seconds since the last keyboard or mouse input, session changes, Bluetooth errors, action previews, and action results. Action entries include the selected action; existing lock event names remain for log compatibility.
- `diagnostics.previous.jsonl`: previous log after rotation at approximately 5 MB.

Logs stay local and have owner-only file permissions. They contain device identifiers and names; review them before sharing. Invalid settings are kept untouched and the app refuses to overwrite them. Move the invalid configuration file aside and relaunch to reset setup.

## Project layout

- `UnlockerCore`: the monitoring engine, proximity and connection rules, calibration, and persisted settings. It has no macOS dependencies, so tests drive it with a simulated Watch and clock.
- `UnlockerPlatform`: Core Bluetooth, session state, the private lock function, screen saver launch, and local storage.
- `Unlocker`: settings window, menu bar, display text, and launch at login.

No root helper, Accessibility permission, or private Bluetooth address access is used. Screen saver mode launches the system ScreenSaverEngine app through NSWorkspace. `SACLockScreenImmediate`, session lock keys, and distributed lock and screen saver notifications are undocumented integrations. Verify them on every supported OS release.

## Release and acceptance

See [release setup](docs/PersonalReleases.md) and the [hardware checklist](docs/HardwareAcceptance.md). Passing unit tests or notarization does not prove Watch tracking. Automatic locking is available for local testing. Watch identity stability, physical walk-away reliability, and actual lock confirmation still need hardware validation. See [personal releases](docs/PersonalReleases.md) for signed builds, Sparkle updates, and GitHub Pages deployment.

## Latch name and icon

The app is now Latch. Its bundle ID, local data directory, and internal Swift target names retain Unlocker for continuity. Existing Watch selection and calibration stay in place. Quit the old copy before opening Latch. When moving the app to its permanent location, register Launch at Login from that copy. See [brand assets](docs/Brand.md).

## Updates and CI

GitHub Actions tests Swift and release tooling, builds a universal development app, and uploads its ZIP. Development builds have updates disabled.

Signed releases are packaged locally with Developer ID, notarized, and signed with Latch’s own Sparkle key. Publishing a `personal-*` GitHub release rebuilds the GitHub Pages appcast. Distribution builds offer **Check for Updates**, automatic update checks, and an opt-in test-build channel. Update installation preserves the bundle identity and local settings.
