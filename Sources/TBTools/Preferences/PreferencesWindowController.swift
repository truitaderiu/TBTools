import AppKit
import SwiftUI

final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private let uiState = PreferencesUIState()
    private let weatherSearchState = WeatherSearchState()
    private let permissions: PermissionsManager

    init(
        store: ConfigStore,
        permissions: PermissionsManager,
        touchBarState: TouchBarUIState,
        onToggleTouchBar: @escaping () -> Void,
        onQuitApp: @escaping () -> Void
    ) {
        self.permissions = permissions
        let rootView = PreferencesView(
            store: store,
            uiState: uiState,
            permissions: permissions,
            touchBarState: touchBarState,
            weatherSearch: weatherSearchState,
            onToggleTouchBar: onToggleTouchBar,
            onQuitApp: onQuitApp
        )
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "TBTools"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 720, height: 540))
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(tab: Int? = nil) {
        if let tab = tab {
            uiState.selectedTab = tab
        }
        permissions.refresh()
        installAppMenu()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Hide Dock icon while keeping Touch Bar running silently in background
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func installAppMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let quitItem = NSMenuItem(
            title: "Surt de TBTools",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Finestra")
        let closeItem = NSMenuItem(
            title: "Tanca",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        windowMenu.addItem(closeItem)
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
