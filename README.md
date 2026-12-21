# Latch

A macOS menu bar app that locks your Mac or starts its screen saver when your Apple Watch moves away.

Choose **Lock Screen** or **Start Screen Saver** under **When I walk away** in Settings, or **Do Nothing** to only preview when Latch would act. Do Nothing is the default. You can make the same choice from the menu bar, and it survives relaunch. Latch requires a fresh nearby signal before arming and waits for confirmation of the selected action.

Screen saver mode starts your macOS screen saver. Your macOS Lock Screen settings control when a password is required. Monitoring pauses while the saver runs. Dismissing it requires a fresh nearby Watch reading before Latch can act again. Changing the selected action also discards earlier readings.

Requires macOS 26+, Xcode with Swift 6.2+, and Python 3.11+. Sparkle 2.9.5 is pinned in Package.resolved.

## Build and run

```sh
./scripts/test.sh
./scripts/build.sh --universal
open build/Latch.app
```

If you also have Latch installed, add `--sign` to use your Developer ID certificate, as releases do. macOS records an unsigned build's menu bar icon by its file path, and the installed copy's icon can then stay hidden.

Settings opens at launch only until you select a Watch, or when Latch has a problem to report. Otherwise, open it from the latch icon in the menu bar. In the **Watch** tab, click **Choose Watch**, grant Bluetooth access, and pick the device whose signal bars change as you move your Watch. Device names are hints, not proof of ownership. Use the same Apple Account on the Mac and Watch; stable identity remains a hardware acceptance requirement.

### Walk-away point

The strip in Settings shows your Watch's signal as a dot and your walk-away point as a line. Latch acts once the dot stays past the line. In the **Watch** tab, drag the line, or set it with a short walk:

1. Sit at your Mac wearing your Watch and click **Start Walk Test**. Stay seated for ten seconds.
2. Click **Start**. Walk to where you want Latch to act, stay for fifteen seconds, then return. You do not need to watch the screen while away.
3. Click **I’m Back** within two minutes. Latch suggests a point between your desk signal and the weaker part of your walk.
4. Click **Use This** to save it. Your delays stay the same.

Unstable, missing, or overlapping readings end the test with a reason and change nothing. Pausing, locking, or sleeping also ends it. Latch does not act during the test. If you do not start the walk within two minutes, the test ends.

Walk away once more to check it. **Recent** in the **General** tab lists the last three times Latch acted and why. With **Do Nothing**, it lists when Latch would have acted. The **Advanced** tab has the delays, passive scanning, logs, and a chart of the signal in dBm.

Latch acts when any of these happens after it arms:

- The signal stays past your walk-away point for the weak signal delay, 5 seconds by default.
- The signal was already past your walk-away point when it stopped, and has been silent for 8 seconds.
- The signal has been silent for the missing signal delay, 30 seconds by default.

Typing or using the mouse holds off the first two until you have stopped for as long as the delay. The third always runs, so someone else using your Mac cannot keep it unlocked once your Watch is out of range. Latch asks macOS how long ago the last input was. It never sees what you type, and needs no extra permission.

Passive mode listens for advertisements instead of maintaining a connection. Use it to compare radio reliability or investigate interference with headphones, keyboards, mice, or Personal Hotspot. Missing signals after monitoring is armed trigger the selected action, or a preview when set to Do Nothing, even if Bluetooth turns off. Pause suspends observation; resume, unlock, and wake require a fresh nearby reading.

Use **Lock Now** or **Start Screen Saver Now** in the menu bar to run the selected action immediately. Recent and the logs show whether it was confirmed. If an action fails, the menu bar icon becomes a warning triangle until one succeeds or the Mac locks. Monitoring resumes when your Watch is nearby again. No password is stored and Latch never unlocks the Mac. Opening at login is optional; put the signed app in a stable location first.

## Diagnostics

**Show in Finder** in the **Advanced** tab opens `~/Library/Application Support/Unlocker/`. It contains:

- `configuration.json`: selected Core Bluetooth UUID, device name, calibration, and walk-away action.
- `recent-actions.json`: the last three actions, with their times and reasons.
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
