import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var quickBarController: QuickBarWindowController?
    private var settingsController: SettingsWindowController?
    private var editorControllers: [EditorWindowController] = []
    private var pinnedControllers: [PinnedWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        setupStatusItem()
        registerHotkeys()

        SettingsStore.shared.onShortcutsChanged = { [weak self] in
            self?.registerHotkeys()
            self?.rebuildStatusMenu()
        }

        // Show the compact Snipping Tool quick bar on first launch so the user immediately sees the app
        showQuickBar()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showQuickBar()
        return true
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Preferences…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MacSnip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "scissors", accessibilityDescription: "MacSnip")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "MacSnip — Snipping Tool"
        }
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        let settings = SettingsStore.shared
        let menu = NSMenu()

        let quickBarItem = NSMenuItem(title: "Open Snipping Bar", action: #selector(showQuickBar), keyEquivalent: "")
        quickBarItem.target = self
        menu.addItem(quickBarItem)

        menu.addItem(.separator())

        let areaItem = NSMenuItem(
            title: "Snip Area (\(settings.areaShortcut.displayString))",
            action: #selector(captureArea),
            keyEquivalent: ""
        )
        areaItem.target = self
        menu.addItem(areaItem)

        let windowItem = NSMenuItem(
            title: "Snip Window (\(settings.windowShortcut.displayString))",
            action: #selector(captureWindow),
            keyEquivalent: ""
        )
        windowItem.target = self
        menu.addItem(windowItem)

        let fullItem = NSMenuItem(
            title: "Snip Fullscreen (\(settings.fullscreenShortcut.displayString))",
            action: #selector(captureFullscreen),
            keyEquivalent: ""
        )
        fullItem.target = self
        menu.addItem(fullItem)

        let delayMenu = NSMenu()
        for delay in CaptureDelay.allCases where delay != .none {
            let item = NSMenuItem(
                title: "Area Snip in \(delay.rawValue)s",
                action: #selector(captureDelayedArea(_:)),
                keyEquivalent: ""
            )
            item.tag = delay.rawValue
            item.target = self
            delayMenu.addItem(item)
        }
        let delaySubmenuItem = NSMenuItem(title: "Delayed Snip", action: nil, keyEquivalent: "")
        delaySubmenuItem.submenu = delayMenu
        menu.addItem(delaySubmenuItem)

        menu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "Preferences…", action: #selector(openSettings), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        let quitItem = NSMenuItem(title: "Quit MacSnip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func registerHotkeys() {
        let settings = SettingsStore.shared
        HotkeyManager.shared.unregisterAll()
        HotkeyManager.shared.register(id: 1, shortcut: settings.areaShortcut) { [weak self] in
            self?.triggerCapture(mode: .area, delay: settings.defaultDelay)
        }
        HotkeyManager.shared.register(id: 2, shortcut: settings.windowShortcut) { [weak self] in
            self?.triggerCapture(mode: .window, delay: settings.defaultDelay)
        }
        HotkeyManager.shared.register(id: 3, shortcut: settings.fullscreenShortcut) { [weak self] in
            self?.triggerCapture(mode: .fullscreen, delay: settings.defaultDelay)
        }
    }

    @objc func showQuickBar() {
        if quickBarController == nil {
            quickBarController = QuickBarWindowController(
                onSnip: { [weak self] mode, delay in
                    self?.triggerCapture(mode: mode, delay: delay)
                },
                onOpenSettings: { [weak self] in
                    self?.openSettings()
                }
            )
        }
        quickBarController?.showBar()
    }

    @objc func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.showSettings()
    }

    @objc private func captureArea() {
        triggerCapture(mode: .area, delay: SettingsStore.shared.defaultDelay)
    }

    @objc private func captureWindow() {
        triggerCapture(mode: .window, delay: SettingsStore.shared.defaultDelay)
    }

    @objc private func captureFullscreen() {
        triggerCapture(mode: .fullscreen, delay: SettingsStore.shared.defaultDelay)
    }

    @objc private func captureDelayedArea(_ sender: NSMenuItem) {
        let delay = CaptureDelay(rawValue: sender.tag) ?? .three
        triggerCapture(mode: .area, delay: delay)
    }

    func triggerCapture(mode: CaptureMode, delay: CaptureDelay) {
        CaptureEngine.shared.startCapture(mode: mode, delay: delay) { [weak self] image in
            guard let self = self, let image = image else { return }
            if SettingsStore.shared.autoCopyOnCapture {
                ImageExportHelper.copyToClipboard(image)
            }
            self.openEditor(with: image)
        }
    }

    func openEditor(with image: NSImage) {
        let controller = EditorWindowController(
            image: image,
            onNewSnip: { [weak self] mode, delay in
                self?.triggerCapture(mode: mode, delay: delay)
            },
            onPinImage: { [weak self] pinnedImage in
                self?.openPinnedWindow(with: pinnedImage)
            },
            onClose: { [weak self] closed in
                self?.editorControllers.removeAll { $0 === closed }
            }
        )
        editorControllers.append(controller)
        controller.showEditor()
    }

    func openPinnedWindow(with image: NSImage) {
        let controller = PinnedWindowController(image: image) { [weak self] closed in
            self?.pinnedControllers.removeAll { $0 === closed }
        }
        pinnedControllers.append(controller)
        controller.showPinned()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
