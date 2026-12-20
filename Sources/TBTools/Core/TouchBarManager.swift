import AppKit
import CDFRBridge

final class TouchBarManager: NSObject, NSTouchBarDelegate, TouchBarDetailPresenter {
    private let configStore: ConfigStore
    private let permissionsManager: PermissionsManager
    private var activeWidgets: [TouchBarWidget] = []
    private var widgetMap: [NSTouchBarItem.Identifier: TouchBarWidget] = [:]
    private var touchBar: NSTouchBar?
    private var detailTouchBar: NSTouchBar?
    private var activeDetailSession: TouchBarDetailSession?
    private var trayItem: NSCustomTouchBarItem?

    private let trayIdentifier = NSTouchBarItem.Identifier("com.sage.tbtools.tray")
    private let emptyEscapeIdentifier = NSTouchBarItem.Identifier("com.sage.tbtools.emptyEscape")
    private let inlineCloseIdentifier = NSTouchBarItem.Identifier("com.sage.tbtools.inlineClose")
    private let backIdentifier = NSTouchBarItem.Identifier("com.sage.tbtools.detailBack")

    private var wakeObservers: [NSObjectProtocol] = []
    private var distributedObserver: NSObjectProtocol?
    private var rePresentWorkItem: DispatchWorkItem?
    private var userRequestedHidden = false
    private var lastAppliedConfig: AppConfig?

    private(set) var isPresented = false {
        didSet {
            onPresentationChanged?(isPresented)
        }
    }

    var onPresentationChanged: ((Bool) -> Void)?
    var onOpenPreferencesPermissions: (() -> Void)?

    init(configStore: ConfigStore, permissionsManager: PermissionsManager) {
        self.configStore = configStore
        self.permissionsManager = permissionsManager
        super.init()
        setupTrayItem()
        setupSystemObservers()
    }

    deinit {
        dismissAndCleanup()
        removeSystemObservers()
    }

    func start() {
        rebuildBar(presentIfNeeded: configStore.config.presentationMode == .full)
    }

    func applyConfig(_ config: AppConfig) {
        // Keep active detail sub-bar open if only the selected weather location changed
        if activeDetailSession != nil, let prev = lastAppliedConfig {
            var normPrev = prev
            var normNext = config
            normPrev.weather.selectedLocationID = nil
            normNext.weather.selectedLocationID = nil
            if normPrev == normNext {
                lastAppliedConfig = config
                return
            }
        }

        clearDetailSession()
        let shouldPresent: Bool
        switch config.presentationMode {
        case .full:
            shouldPresent = !userRequestedHidden
        case .controlStripButton:
            shouldPresent = isPresented && !userRequestedHidden
        }
        rebuildBar(presentIfNeeded: shouldPresent)
    }

    func togglePresentation() {
        if isPresented {
            userRequestedHidden = true
            hideBar()
        } else {
            userRequestedHidden = false
            presentBar()
        }
    }

    func showBar() {
        userRequestedHidden = false
        presentBar()
    }

    func hideBar() {
        clearDetailSession()
        if let bar = touchBar {
            if configStore.config.presentationMode == .controlStripButton {
                TBMinimizeSystemModalTouchBar(bar)
            } else {
                TBDismissSystemModalTouchBar(bar)
            }
        }
        stopAllWidgets()
        isPresented = false
        updateTrayPresence()
    }

    func dismissAndCleanup() {
        rePresentWorkItem?.cancel()
        clearDetailSession()
        if let bar = touchBar {
            TBDismissSystemModalTouchBar(bar)
        }
        stopAllWidgets()
        if let trayItem = trayItem {
            TBSetControlStripPresence(trayIdentifier, false)
            TBRemoveSystemTrayItem(trayItem)
        }
        isPresented = false
    }

    // MARK: - TouchBarDetailPresenter

    func presentDetail(_ session: TouchBarDetailSession) {
        clearDetailSession()
        activeDetailSession = session

        let detailBar = NSTouchBar()
        detailBar.delegate = self
        detailBar.escapeKeyReplacementItemIdentifier = backIdentifier
        detailBar.defaultItemIdentifiers = session.itemIdentifiers
        detailTouchBar = detailBar

        let placement: Int64 = (configStore.config.presentationMode == .full && !configStore.config.keepMacControlStrip) ? 1 : 0
        TBSetSystemModalShowsCloseBox(false)
        let ok = TBPresentSystemModalTouchBar(detailBar, placement, trayIdentifier)
        if ok {
            session.start()
        } else {
            clearDetailSession()
        }
    }

    func dismissDetail() {
        guard activeDetailSession != nil || detailTouchBar != nil else { return }
        clearDetailSession()
        if !userRequestedHidden {
            presentBar()
        }
    }

    func openPreferencesPermissions() {
        onOpenPreferencesPermissions?()
    }

    private func clearDetailSession() {
        if let session = activeDetailSession {
            session.stop()
            activeDetailSession = nil
        }
        if let detailBar = detailTouchBar {
            TBDismissSystemModalTouchBar(detailBar)
            detailTouchBar = nil
        }
    }

    // MARK: - Tray Item

    private func setupTrayItem() {
        let item = NSCustomTouchBarItem(identifier: trayIdentifier)
        let button = NSButton(
            image: TBStyle.symbolImage("rectangle.bottomthird.inset.filled", pointSize: 15, weight: .medium)
                ?? NSImage(),
            target: self,
            action: #selector(handleTrayTap)
        )
        button.bezelColor = NSColor(white: 0.25, alpha: 1.0)
        item.view = button
        self.trayItem = item
    }

    @objc private func handleTrayTap() {
        togglePresentation()
    }

    @objc private func handleEscapeClose() {
        if activeDetailSession != nil {
            dismissDetail()
        } else {
            togglePresentation()
        }
    }

    @objc private func handleDetailBack() {
        dismissDetail()
    }

    private func updateTrayPresence() {
        guard let trayItem = trayItem else { return }
        switch configStore.config.presentationMode {
        case .full:
            if configStore.config.keepMacControlStrip {
                TBSetControlStripPresence(trayIdentifier, false)
                TBRemoveSystemTrayItem(trayItem)
            } else {
                TBAddSystemTrayItem(trayItem)
                TBSetControlStripPresence(trayIdentifier, false)
            }
        case .controlStripButton:
            TBAddSystemTrayItem(trayItem)
            TBSetControlStripPresence(trayIdentifier, true)
        }
    }

    // MARK: - Build & Present

    private func rebuildBar(presentIfNeeded: Bool) {
        let wasPresented = isPresented
        if let existing = touchBar, wasPresented {
            TBDismissSystemModalTouchBar(existing)
        }
        stopAllWidgets()

        let config = configStore.config
        lastAppliedConfig = config
        let enabledEntries = config.widgets.filter(\.isEnabled)
        let newWidgets = enabledEntries.map { makeWidget(for: $0.kind, config: config) }

        activeWidgets = newWidgets
        widgetMap = Dictionary(uniqueKeysWithValues: newWidgets.map { ($0.identifier, $0) })

        let bar = NSTouchBar()
        bar.delegate = self
        bar.escapeKeyReplacementItemIdentifier = emptyEscapeIdentifier

        var identifiers = newWidgets.map(\.identifier)
        let shouldShowClose = (config.presentationMode == .controlStripButton)
            || (config.closeButtonStyle == .compact)
        if shouldShowClose {
            if let appsIdx = newWidgets.firstIndex(where: { $0.kind == .openApps }) {
                identifiers.insert(inlineCloseIdentifier, at: appsIdx + 1)
            } else {
                identifiers.insert(inlineCloseIdentifier, at: 0)
            }
        }
        bar.defaultItemIdentifiers = identifiers
        touchBar = bar

        updateTrayPresence()

        if presentIfNeeded {
            presentBar()
        } else {
            isPresented = false
        }
    }

    private func presentBar() {
        guard let bar = touchBar else { return }
        let config = configStore.config

        let placement: Int64
        switch config.presentationMode {
        case .full:
            placement = config.keepMacControlStrip ? 0 : 1
        case .controlStripButton:
            placement = 0
        }

        updateTrayPresence()
        // Never display the bulky native macOS modal close box; we render our own tiny escape replacement.
        TBSetSystemModalShowsCloseBox(false)

        let ok = TBPresentSystemModalTouchBar(bar, placement, trayIdentifier)
        if ok {
            startAllWidgets()
            isPresented = true
        } else {
            NSLog("TBTools: no s'ha pogut presentar la Touch Bar modal del sistema.")
            isPresented = false
        }
    }

    private func startAllWidgets() {
        for widget in activeWidgets {
            widget.start()
        }
    }

    private func stopAllWidgets() {
        for widget in activeWidgets {
            widget.stop()
        }
    }

    private func makeWidget(for kind: WidgetKind, config: AppConfig) -> TouchBarWidget {
        switch kind {
        case .openApps:
            return OpenAppsWidget(options: config.openApps)
        case .clock:
            return ClockWidget(options: config.clock, detailPresenter: self)
        case .date:
            return DateWidget(options: config.date, detailPresenter: self)
        case .weather:
            return WeatherWidget(configStore: configStore, detailPresenter: self, permissionsManager: permissionsManager)
        case .battery:
            return BatteryWidget(options: config.battery, detailPresenter: self)
        case .systemStats:
            return SystemStatsWidget(options: config.systemStats, detailPresenter: self)
        case .network:
            return NetworkWidget(options: config.network, detailPresenter: self)
        case .media:
            return MediaWidget(options: config.media)
        case .volumeBrightness:
            return VolumeBrightnessWidget(options: config.volumeBrightness)
        case .quickActions:
            return QuickActionsWidget(options: config.quickActions) { [weak self] in
                self?.togglePresentation()
            }
        case .pomodoro:
            return PomodoroWidget(options: config.pomodoro, detailPresenter: self)
        }
    }

    // MARK: - NSTouchBarDelegate

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        if identifier == emptyEscapeIdentifier {
            let item = NSCustomTouchBarItem(identifier: emptyEscapeIdentifier)
            let spacer = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: TBStyle.barHeight))
            spacer.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                spacer.widthAnchor.constraint(equalToConstant: 1),
                spacer.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            item.view = spacer
            return item
        }
        if identifier == inlineCloseIdentifier {
            return makeInlineCloseItem()
        }
        if identifier == backIdentifier {
            return makeBackItem()
        }
        if touchBar === detailTouchBar, let session = activeDetailSession {
            return session.makeItem(for: identifier)
        }
        return widgetMap[identifier]?.makeTouchBarItem()
    }

    private func makeInlineCloseItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: inlineCloseIdentifier)
        let btn = NSButton(
            image: TBStyle.symbolImage(
                "xmark",
                pointSize: 9.0,
                weight: .medium,
                color: NSColor(white: 0.62, alpha: 1.0)
            ) ?? NSImage(),
            target: self,
            action: #selector(handleEscapeClose)
        )
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.backgroundColor = NSColor.clear.cgColor
        btn.layer?.cornerRadius = 0
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 20),
            btn.heightAnchor.constraint(equalToConstant: 24)
        ])
        item.view = btn
        return item
    }

    private func makeBackItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: backIdentifier)
        let pill = TBPillContainerView(
            backgroundColor: TBStyle.pillBackgroundActive,
            cornerRadius: TBStyle.pillCornerRadius
        )
        pill.layer?.masksToBounds = true

        let icon = NSImageView(
            image: TBStyle.symbolImage("chevron.left", pointSize: 12, weight: .semibold, color: .white) ?? NSImage()
        )
        icon.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(icon)

        NSLayoutConstraint.activate([
            pill.widthAnchor.constraint(equalToConstant: 28),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
            icon.centerXAnchor.constraint(equalTo: pill.centerXAnchor, constant: -0.5),
            icon.centerYAnchor.constraint(equalTo: pill.centerYAnchor)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleDetailBack))
        pill.addGestureRecognizer(click)

        item.view = pill
        return item
    }

    // MARK: - Wake / Unlock Observers

    private func setupSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeNames: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        for name in wakeNames {
            let obs = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleRePresent()
            }
            wakeObservers.append(obs)
        }

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleRePresent()
        }
    }

    private func removeSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in wakeObservers {
            wsCenter.removeObserver(obs)
        }
        wakeObservers.removeAll()
        if let distributedObserver = distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
    }

    private func scheduleRePresent() {
        rePresentWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.configStore.config.presentationMode == .full && !self.userRequestedHidden {
                self.presentBar()
            }
        }
        rePresentWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
}
