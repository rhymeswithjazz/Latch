import AppKit
import SwiftUI

// SwiftUI only draws toolbar tabs in a Settings scene, which a menu bar app cannot reliably open from AppKit.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Tab: Int { case general, watch, advanced }

    private let model: AppModel
    private let tabs = NSTabViewController()
    private let window: NSWindow

    init(model: AppModel, updater: SoftwareUpdater) {
        self.model = model
        window = NSWindow(contentViewController: tabs)
        super.init()
        tabs.tabStyle = .toolbar
        add("General", symbol: "gearshape", GeneralSettings(model: model, updater: updater) { [weak self] in self?.select(.watch) })
        add("Watch", symbol: "applewatch", WatchSettings(model: model))
        add("Advanced", symbol: "slider.horizontal.3", AdvancedSettings(model: model, updater: updater))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        if !window.setFrameUsingName("UnlockerDiagnostics") { window.center() }
        window.setFrameAutosaveName("UnlockerDiagnostics")
    }

    func show(_ tab: Tab? = nil) {
        if let tab { select(tab) }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.isWindowVisible = window.occlusionState.contains(.visible)
    }

    private func select(_ tab: Tab) { tabs.selectedTabViewItemIndex = tab.rawValue }

    private func add(_ title: String, symbol: String, _ content: some View) {
        let controller = NSHostingController(rootView: content.frame(width: 500).fixedSize(horizontal: false, vertical: true).tint(.teal))
        controller.sizingOptions = .preferredContentSize
        controller.title = title
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
    }
}
