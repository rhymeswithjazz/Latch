import AppKit
import Observation
import SwiftUI
import UnlockerCore
import UnlockerPlatform

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let model = AppModel()
    let updater = SoftwareUpdater()
    private var windowController: NSWindowController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        updater.start()
        model.start()
        installStatusItem()
        if model.needsSetup { showSettings() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func showSettings() {
        if windowController == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, updater: updater)))
            window.title = "Latch Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 650, height: 680))
            window.contentMinSize = NSSize(width: 600, height: 560)
            window.isReleasedWhenClosed = false
            if !window.setFrameUsingName("UnlockerDiagnostics") { window.center() }
            window.setFrameAutosaveName("UnlockerDiagnostics")
            window.delegate = self
            windowController = NSWindowController(window: window)
        }
        windowController?.showWindow(nil)
        windowController?.window?.deminiaturize(nil)
        windowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.isWindowVisible = windowController?.window?.occlusionState.contains(.visible) == true
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        item.isVisible = true
        observeMenuBarState()
        item.button?.toolTip = "Latch — Watch proximity"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        menuNeedsUpdate(menu)
        model.engine.record("menuBarRegistered", ["visible": String(item.isVisible), "hasButton": String(item.button != nil),
                                                  "hasImage": String(item.button?.image != nil)])
    }

    private func observeMenuBarState() {
        withObservationTracking {
            let icon = model.menuBarIcon
            statusItem?.button?.image = Self.image(for: icon)
            statusItem?.button?.setAccessibilityLabel(icon == .needsAttention ? "Latch needs attention" : "Latch")
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeMenuBarState() }
        }
    }

    private static func image(for icon: MenuBarIcon) -> NSImage? {
        switch icon {
        case .watching: latchImage(paused: false)
        case .paused: latchImage(paused: true)
        case .needsAttention:
            NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Latch needs attention")
        }
    }

    private static func latchImage(paused: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let housing = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 4, width: 10, height: 10), xRadius: 2, yRadius: 2)
            let keeper = NSBezierPath(roundedRect: NSRect(x: 15.5, y: 4, width: 3, height: 10), xRadius: 1, yRadius: 1)
            let bolt = NSBezierPath(rect: NSRect(x: 9, y: 7, width: 7, height: 4))
            for path in [housing, keeper, bolt] {
                if paused { path.lineWidth = 1.25; path.stroke() }
                else { path.fill() }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Latch"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refreshLive()
        menu.removeAllItems()
        var titles = [model.automatic ? "Latch · \(model.action.automaticModeTitle) on" : "Latch · \(model.action.automaticModeTitle) off",
                      model.status, "\(model.selectedName) · \(model.signal)"]
        if model.engine.lastActionFailed { titles.insert("Last attempt: \(model.action.failedTitle)", at: 1) }
        for title in titles {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        addItem("Settings…", action: #selector(showSettings), to: menu)
        addItem(model.engine.paused ? "Resume Monitoring" : "Pause Monitoring", action: #selector(togglePaused), to: menu)
        addItem("Turn \(model.automatic ? "Off" : "On") \(model.action.automaticModeTitle)", action: #selector(toggleWalkAwayAction),
                enabled: model.engine.canChangeAction, to: menu)
        addItem(model.action.manualTitle, action: #selector(runActionNow), enabled: model.engine.canRunAction, to: menu)
        menu.addItem(.separator())
        addItem("Check for Updates…", action: #selector(checkForUpdates), enabled: updater.canCheckForUpdates, to: menu)
        addItem("Reveal Diagnostic Logs", action: #selector(revealLogs), to: menu)
        addItem("Quit Latch", action: #selector(quit), to: menu)
    }

    private func addItem(_ title: String, action: Selector, enabled: Bool = true, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc private func togglePaused() { model.engine.togglePaused() }
    @objc private func toggleWalkAwayAction() { model.engine.toggleWalkAwayAction() }
    @objc private func runActionNow() { model.engine.runActionNow() }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
    @objc private func revealLogs() { model.revealDiagnostics() }
    @objc private func quit() { NSApp.terminate(nil) }

}

@main
struct UnlockerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…", action: delegate.showSettings).keyboardShortcut(",")
            }
        }
    }
}

private struct SettingsView: View {
    @Bindable var model: AppModel
    @ObservedObject var updater: SoftwareUpdater
    @State private var deviceSearch = ""
    @State private var changingWatch = false

    private var matchingDevices: [NearbyDevice] {
        let query = deviceSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.live.devices.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.uuidString.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Watch proximity").font(.largeTitle.bold())
                Text("Latch runs from the latch icon in your menu bar.").foregroundStyle(.secondary)
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("When I walk away", selection: Binding(get: { model.engine.walkAwayAction }, set: { model.engine.setWalkAwayAction($0) })) {
                            Text("Do Nothing").tag(DepartureAction?.none)
                            ForEach(DepartureAction.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                        }
                        .disabled(!model.engine.canChangeAction)
                        switch model.engine.walkAwayAction {
                        case nil:
                            Text("Latch only shows when it would \(model.action.verb), under Action previews.")
                                .font(.caption).foregroundStyle(.secondary)
                        case .startScreenSaver:
                            Text("Uses your macOS screen saver. Your Lock Screen settings control when a password is required.")
                                .font(.caption).foregroundStyle(.secondary)
                        case .lockScreen:
                            EmptyView()
                        }
                        Text(model.status).font(.headline)
                        Text("\(model.selectedName) · \(model.signal)")
                        if let age = model.live.sampleAge {
                            Text("Last valid sample \(Int(age)) seconds ago").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(model.lastEvent).font(.caption)
                        HStack {
                            Button(model.engine.paused ? "Resume" : "Pause") { model.engine.togglePaused() }
                            Spacer()
                            Button("Quit Latch") { NSApp.terminate(nil) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(model.problems, id: \.self) { Text($0).foregroundStyle(.red).textSelection(.enabled) }
                DisclosureGroup(model.engine.selectedID == nil ? "Select your Watch" : "\(model.selectedName) · Change Watch", isExpanded: Binding(get: { model.engine.selectedID == nil || changingWatch }, set: { changingWatch = $0 })) {
                    VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Select your Watch").font(.headline)
                        Spacer()
                        Button(model.engine.scanning ? "Scanning…" : "Scan for 60 seconds") { model.engine.scan() }
                            .disabled(model.engine.scanning)
                    }
                    Text(model.engine.signalSourceStatus).font(.caption).foregroundStyle(.secondary)
                    Text("Use the same Apple Account on both devices. Move your Watch closer and farther away to identify its signal. Names alone do not prove identity.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("Search by name or device ID", text: $deviceSearch)
                        .textFieldStyle(.roundedBorder)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(matchingDevices) { device in
                                let stale = model.live.uptime - device.lastSeen > 60
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(device.name)
                                            .fontWeight(device.id == model.engine.selectedID ? .semibold : .regular)
                                            .lineLimit(1)
                                        Text(device.id.uuidString)
                                            .font(.caption2.monospaced()).foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    Text(stale ? "Not seen" : "\(device.rssi) dBm")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 70, alignment: .trailing)
                                    Button(device.id == model.engine.selectedID ? "Selected" : "Select") { model.engine.select(device) }
                                        .frame(width: 70)
                                        .disabled(!model.engine.canSave || stale || device.id == model.engine.selectedID)
                                }
                                .frame(height: 56)
                                Divider()
                            }
                            if matchingDevices.isEmpty {
                                Text(deviceSearch.isEmpty ? "No devices discovered yet." : "No matching devices.")
                                    .foregroundStyle(.secondary).padding(.vertical, 16)
                            }
                        }.padding(.horizontal, 8)
                    }
                    .frame(height: 220)
                    .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                    Text("Rows stay in discovery order. New devices appear at the bottom. Scan again to clear old results.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                }
                CalibrationView(model: model)
                SignalSettingsView(model: model)
                SignalHistoryView(model: model)
                Divider()
                DisclosureGroup("Advanced settings") {
                    VStack(alignment: .leading, spacing: 10) {
                    Stepper("Weak signal delay: \(Int(model.weakDelay)) seconds", value: $model.weakDelay, in: 1 ... 60)
                    Stepper("Missing signal delay: \(Int(model.missingDelay)) seconds", value: $model.missingDelay, in: 5 ... 300, step: 5)
                    Text("If the signal was already weak when it stopped, Latch waits only \(Int(MonitorSettings.fadedSignalDelay)) seconds. Typing or using the mouse holds Latch off until the missing signal delay runs out.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Passive scanning", isOn: $model.passive)
                    Text("Passive scanning avoids holding a connection, but readings may arrive less often.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Save advanced settings") {
                        model.engine.setTiming(weakSignalDelay: model.weakDelay, missingSignalDelay: model.missingDelay, passive: model.passive)
                    }.disabled(!model.engine.canSave)
                    Divider()
                    Button(model.action.manualTitle) { model.engine.runActionNow() }.disabled(!model.engine.canRunAction)
                    Text("This runs the selected action now. The guided test only previews it.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Divider()
                Toggle("Launch at login", isOn: Binding(get: { model.loginEnabled }, set: { model.setLogin($0) }))
                if updater.isEnabled {
                    Button("Check for Updates…") { updater.checkForUpdates() }.disabled(!updater.canCheckForUpdates)
                    Toggle("Automatically check for updates", isOn: Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.setAutomaticallyChecks($0) }))
                    Toggle("Include test builds", isOn: $updater.includeTestBuilds)
                } else {
                    Text("Updates are disabled in development builds.").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Reveal Diagnostic Logs") { model.revealDiagnostics() }
                    Text("Logs stay on this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding(24)
        }.frame(minWidth: 600, minHeight: 560)
    }
}
