import AppKit
import Observation
import UnlockerCore

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let openSettings: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: AppModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init()
        item.isVisible = true
        observeGlyph()
        item.button?.toolTip = "Latch"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        model.engine.record("menuBarRegistered", ["visible": String(item.isVisible), "hasButton": String(item.button != nil),
                                                  "hasImage": String(item.button?.image != nil)])
    }

    private func observeGlyph() {
        withObservationTracking {
            let glyph = model.glyph
            item.button?.image = glyph.image
            item.button?.setAccessibilityLabel(glyph == .needsAttention ? "Latch needs attention" : "Latch")
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeGlyph() }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let engine = model.engine
        let status = engine.status
        menu.removeAllItems()

        add(status.title, #selector(showSettings), to: menu).subtitle = status.menuNote
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: "When I walk away"))
        for choice in DepartureAction.allCases.reversed().map(Optional.some) + [nil] {
            let item = add(choice?.title ?? "Do Nothing", #selector(chooseAction), enabled: engine.canChangeAction, to: menu)
            item.representedObject = choice?.rawValue
            item.state = choice == engine.walkAwayAction ? .on : .off
        }
        menu.addItem(.separator())

        add(model.action.manualTitle, #selector(runActionNow), enabled: engine.canRunAction, to: menu)
        add(engine.paused ? "Resume" : "Pause", #selector(togglePaused), to: menu)
        menu.addItem(.separator())

        add("Settings…", #selector(showSettings), key: ",", to: menu)
        add("Quit Latch", #selector(quit), key: "q", to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "", enabled: Bool = true, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
        return item
    }

    @objc private func showSettings() { openSettings() }
    @objc private func togglePaused() { model.engine.togglePaused() }
    @objc private func runActionNow() { model.engine.runActionNow() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func chooseAction(_ item: NSMenuItem) {
        model.engine.setWalkAwayAction((item.representedObject as? String).flatMap(DepartureAction.init))
    }
}
