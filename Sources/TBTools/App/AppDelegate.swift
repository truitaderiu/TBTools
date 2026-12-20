import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configStore = ConfigStore()
    private let permissionsManager = PermissionsManager()
    private let touchBarUIState = TouchBarUIState()
    private lazy var touchBarManager = TouchBarManager(configStore: configStore, permissionsManager: permissionsManager)
    private lazy var preferencesController = PreferencesWindowController(
        store: configStore,
        permissions: permissionsManager,
        touchBarState: touchBarUIState,
        onToggleTouchBar: { [weak self] in
            self?.touchBarManager.togglePresentation()
        },
        onQuitApp: {
            NSApp.terminate(nil)
        }
    )
    private var hotKeyManager: HotKeyManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchAtLoginManager.setEnabled(configStore.config.launchAtLogin)

        configStore.onChange = { [weak self] updatedConfig in
            DispatchQueue.main.async {
                self?.touchBarManager.applyConfig(updatedConfig)
            }
        }

        touchBarManager.onPresentationChanged = { [weak self] presented in
            DispatchQueue.main.async {
                self?.touchBarUIState.isPresented = presented
            }
        }

        touchBarManager.onOpenPreferencesPermissions = { [weak self] in
            DispatchQueue.main.async {
                self?.preferencesController.show(tab: 2)
            }
        }

        let hotKey = HotKeyManager { [weak self] in
            self?.touchBarManager.togglePresentation()
        }
        hotKey.registerToggleHotKey()
        hotKeyManager = hotKey

        touchBarManager.start()

        // Open dedicated configuration window unless launched silently at login (--background)
        if !CommandLine.arguments.contains("--background") {
            preferencesController.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferencesController.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        touchBarManager.dismissAndCleanup()
    }
}
