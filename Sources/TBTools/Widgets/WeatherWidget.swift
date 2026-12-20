import AppKit
import CoreLocation

final class WeatherWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .weather
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.weather")

    private let configStore: ConfigStore
    private weak var detailPresenter: TouchBarDetailPresenter?
    private weak var permissionsManager: PermissionsManager?

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var locationObserver: NSObjectProtocol?
    private var iconView: NSImageView?
    private var tempLabel: NSTextField?

    private var snapshot: TempsSnapshot?
    private var isFetching = false
    private weak var activeDetailSession: WeatherDetailSession?

    private var options: WeatherOptions {
        configStore.config.weather
    }

    init(
        configStore: ConfigStore,
        detailPresenter: TouchBarDetailPresenter?,
        permissionsManager: PermissionsManager?
    ) {
        self.configStore = configStore
        self.detailPresenter = detailPresenter
        self.permissionsManager = permissionsManager
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        icon.image = TBStyle.symbolImage("cloud.sun.fill", pointSize: 13, color: TBStyle.accentAmber)

        let label = TBStyle.makeLabel(
            "--°",
            font: TBStyle.monoFont(size: 12, weight: .semibold),
            color: TBStyle.primaryText,
            alignment: .left
        )

        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.iconView = icon
        self.tempLabel = label
        updatePill()

        item.view = pill
        return item
    }

    func start() {
        stop()
        if options.useCurrentLocation, permissionsManager?.locationAuthorized == true {
            permissionsManager?.requestSingleLocationUpdate()
        }
        refreshNow()

        let interval = TimeInterval(max(5, min(60, options.refreshMinutes)) * 60)
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshNow()
        }

        locationObserver = NotificationCenter.default.addObserver(
            forName: .tbToolsLocationDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.activeDetailSession?.refreshPlaceName()
            if self.options.useCurrentLocation && self.options.selectedLocationID == nil {
                self.refreshNow()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if let obs = locationObserver {
            NotificationCenter.default.removeObserver(obs)
            locationObserver = nil
        }
    }

    @objc private func handleTap() {
        guard let presenter = detailPresenter else { return }
        if options.useCurrentLocation && permissionsManager?.locationAuthorized == true && permissionsManager?.currentPlaceName == nil {
            permissionsManager?.requestSingleLocationUpdate()
        }
        let fallbackName = resolveCoordinates().label
        let session = WeatherDetailSession(
            initialSnapshot: snapshot,
            cityNameFallback: fallbackName,
            configStore: configStore,
            currentPlaceNameProvider: { [weak self] in
                guard let self = self else { return nil }
                if let name = self.permissionsManager?.currentPlaceName, !name.isEmpty {
                    return name
                }
                if let muni = self.snapshot?.xemaInfo?.stationName.split(separator: "-").first {
                    let trimmed = muni.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty && self.options.selectedLocationID == nil {
                        return trimmed
                    }
                }
                return nil
            },
            currentLocationProvider: { [weak self] in
                guard let self = self, self.permissionsManager?.locationAuthorized == true else { return nil }
                return self.permissionsManager?.currentLocation?.coordinate
            },
            onRefresh: { [weak self] completion in
                self?.refreshNow(force: true, completion: completion)
            },
            onSelectLocation: { [weak self] locationID, completion in
                guard let self = self else { return }
                self.configStore.selectWeatherLocation(locationID)
                self.refreshNow(force: true, completion: completion)
            }
        )
        self.activeDetailSession = session
        presenter.presentDetail(session)
    }

    private func resolveCoordinates() -> (lat: Double, lon: Double, label: String) {
        let opts = options
        if let selectedID = opts.selectedLocationID,
           let saved = opts.savedLocations.first(where: { $0.id == selectedID }) {
            return (saved.latitude, saved.longitude, saved.name)
        }
        if opts.useCurrentLocation,
           permissionsManager?.locationAuthorized == true,
           let loc = permissionsManager?.currentLocation {
            return (loc.coordinate.latitude, loc.coordinate.longitude, permissionsManager?.currentPlaceName ?? "Ubicació actual")
        }
        if let first = opts.savedLocations.first {
            return (first.latitude, first.longitude, first.name)
        }
        return (41.3874, 2.1686, "Barcelona")
    }

    private func refreshNow(force: Bool = false, completion: ((TempsSnapshot?) -> Void)? = nil) {
        if isFetching && !force {
            completion?(snapshot)
            return
        }
        isFetching = true
        let coords = resolveCoordinates()
        let xemaEnabled = options.xemaOverrideEnabled

        Task { [weak self] in
            do {
                let result = try await TempsWeatherEngine.shared.fetchWeather(
                    latitude: coords.lat,
                    longitude: coords.lon,
                    cityName: coords.label,
                    xemaOverrideEnabled: xemaEnabled
                )
                await MainActor.run {
                    guard let self = self else { return }
                    self.isFetching = false
                    self.snapshot = result
                    self.updatePill()
                    completion?(result)
                }
            } catch {
                NSLog("TBTools Temps error: \(error.localizedDescription)")
                await MainActor.run {
                    guard let self = self else { return }
                    self.isFetching = false
                    completion?(self.snapshot)
                }
            }
        }
    }

    private func updatePill() {
        guard let iconView = iconView, let tempLabel = tempLabel else { return }
        guard let s = snapshot else {
            iconView.image = TBStyle.symbolImage("cloud.sun.fill", pointSize: 13, color: TBStyle.secondaryText)
            tempLabel.stringValue = "--°"
            return
        }
        let symbol = TempsWMOHelper.symbolName(for: s.conditionWmoCode, isDay: s.isDay)
        let color = TempsWMOHelper.symbolColor(for: s.conditionWmoCode, isDay: s.isDay)
        iconView.image = TBStyle.symbolImage(symbol, pointSize: 13.5, weight: .medium, color: color)
        tempLabel.stringValue = String(format: "%.0f°", s.temperature)
    }
}

// MARK: - Weather Detail Sub-Bar (Hourly ↔ Locations Switcher)

private final class WeatherDetailSession: NSObject, TouchBarDetailSession {
    private enum DisplayMode {
        case hourly
        case locations
    }

    private var snapshot: TempsSnapshot?
    private let cityNameFallback: String
    private let configStore: ConfigStore
    private let currentPlaceNameProvider: () -> String?
    private let currentLocationProvider: () -> CLLocationCoordinate2D?
    private let onRefresh: (@escaping (TempsSnapshot?) -> Void) -> Void
    private let onSelectLocation: (String?, @escaping (TempsSnapshot?) -> Void) -> Void

    private var mode: DisplayMode = .hourly
    private var locationChoices: [String?] = []
    private var isLoadingPreviews = false
    private var isStopped = false

    private let summaryID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.weather.summary")
    private let middleID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.weather.hourly")
    private let statsID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.weather.stats")

    private var summaryPill: TBPillContainerView?
    private var summaryTitleLabel: NSTextField?
    private var summarySubLabel: NSTextField?
    private var middleStack: NSStackView?
    private var middleScroll: NSScrollView?
    private var statsTopLabel: NSTextField?
    private var statsBottomLabel: NSTextField?

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        [summaryID, middleID, statsID]
    }

    init(
        initialSnapshot: TempsSnapshot?,
        cityNameFallback: String,
        configStore: ConfigStore,
        currentPlaceNameProvider: @escaping () -> String?,
        currentLocationProvider: @escaping () -> CLLocationCoordinate2D?,
        onRefresh: @escaping (@escaping (TempsSnapshot?) -> Void) -> Void,
        onSelectLocation: @escaping (String?, @escaping (TempsSnapshot?) -> Void) -> Void
    ) {
        self.snapshot = initialSnapshot
        self.cityNameFallback = cityNameFallback
        self.configStore = configStore
        self.currentPlaceNameProvider = currentPlaceNameProvider
        self.currentLocationProvider = currentLocationProvider
        self.onRefresh = onRefresh
        self.onSelectLocation = onSelectLocation
        super.init()
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case summaryID:
            let item = NSCustomTouchBarItem(identifier: summaryID)
            let pill = TBPillContainerView()

            let title = TBStyle.makeLabel(cityNameFallback, font: TBStyle.monoFont(size: 11, weight: .semibold), color: .white)
            let sub = TBStyle.makeLabel("Carregant…", font: NSFont.systemFont(ofSize: 8.5, weight: .medium), color: TBStyle.secondaryText)
            let vStack = NSStackView(views: [title, sub])
            vStack.orientation = .vertical
            vStack.spacing = -1
            vStack.alignment = .leading
            vStack.translatesAutoresizingMaskIntoConstraints = false

            let chevron = NSImageView(
                image: TBStyle.symbolImage("chevron.up.chevron.down", pointSize: 8.5, weight: .semibold, color: TBStyle.secondaryText) ?? NSImage()
            )
            chevron.translatesAutoresizingMaskIntoConstraints = false
            chevron.widthAnchor.constraint(equalToConstant: 10).isActive = true

            let hStack = NSStackView(views: [vStack, chevron])
            hStack.orientation = .horizontal
            hStack.spacing = 6
            hStack.alignment = .centerY
            hStack.translatesAutoresizingMaskIntoConstraints = false

            pill.addSubview(hStack)
            NSLayoutConstraint.activate([
                hStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                hStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -7),
                hStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])

            let click = NSClickGestureRecognizer(target: self, action: #selector(toggleModeTapped))
            pill.addGestureRecognizer(click)

            self.summaryPill = pill
            self.summaryTitleLabel = title
            self.summarySubLabel = sub
            item.view = pill
            return item

        case middleID:
            let item = NSCustomTouchBarItem(identifier: middleID)
            let stack = NSStackView()
            stack.orientation = .horizontal
            stack.spacing = 4
            stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            stack.translatesAutoresizingMaskIntoConstraints = false

            let doc = NSView()
            doc.translatesAutoresizingMaskIntoConstraints = false
            doc.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
                stack.topAnchor.constraint(equalTo: doc.topAnchor),
                stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
                doc.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])

            let scroll = NSScrollView()
            scroll.documentView = doc
            scroll.hasHorizontalScroller = false
            scroll.hasVerticalScroller = false
            scroll.drawsBackground = false
            scroll.borderType = .noBorder
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.setContentHuggingPriority(.defaultLow, for: .horizontal)
            scroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            scroll.heightAnchor.constraint(equalToConstant: TBStyle.barHeight).isActive = true

            self.middleStack = stack
            self.middleScroll = scroll
            item.view = scroll
            return item

        case statsID:
            let item = NSCustomTouchBarItem(identifier: statsID)
            let pill = TBPillContainerView()

            let top = TBStyle.makeLabel("↓--° ↑--°", font: TBStyle.monoFont(size: 9.5, weight: .medium), color: .white)
            let bottom = TBStyle.makeLabel("-- km/h · --%", font: TBStyle.monoFont(size: 8.5, weight: .medium), color: TBStyle.secondaryText)
            let vStack = NSStackView(views: [top, bottom])
            vStack.orientation = .vertical
            vStack.spacing = -1
            vStack.alignment = .trailing
            vStack.translatesAutoresizingMaskIntoConstraints = false

            let refreshBtn = NSButton(
                image: TBStyle.symbolImage("arrow.clockwise", pointSize: 10.5, weight: .medium, color: TBStyle.secondaryText) ?? NSImage(),
                target: self,
                action: #selector(refreshTapped)
            )
            refreshBtn.isBordered = false
            refreshBtn.translatesAutoresizingMaskIntoConstraints = false

            let hStack = NSStackView(views: [vStack, refreshBtn])
            hStack.orientation = .horizontal
            hStack.spacing = 6
            hStack.alignment = .centerY
            hStack.translatesAutoresizingMaskIntoConstraints = false

            pill.addSubview(hStack)
            NSLayoutConstraint.activate([
                refreshBtn.widthAnchor.constraint(equalToConstant: 20),
                hStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
                hStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
                hStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])

            self.statsTopLabel = top
            self.statsBottomLabel = bottom
            item.view = pill
            return item

        default:
            return nil
        }
    }

    func start() {
        isStopped = false
        render()
        if snapshot == nil {
            refreshTapped()
        }
    }

    func stop() {
        isStopped = true
    }

    func refreshPlaceName() {
        if mode == .locations {
            render()
        }
    }

    @objc private func toggleModeTapped() {
        mode = (mode == .hourly) ? .locations : .hourly
        render()
    }

    @objc private func refreshTapped() {
        summarySubLabel?.stringValue = "Actualitzant…"
        onRefresh { [weak self] updated in
            self?.snapshot = updated
            self?.render()
        }
    }

    @objc private func locationPillTapped(_ recognizer: NSClickGestureRecognizer) {
        guard let raw = recognizer.view?.identifier?.rawValue,
              let idx = Int(raw),
              locationChoices.indices.contains(idx) else { return }
        let chosenID = locationChoices[idx]
        mode = .hourly
        summarySubLabel?.stringValue = "Canviant ubicació…"
        summarySubLabel?.textColor = TBStyle.secondaryText
        onSelectLocation(chosenID) { [weak self] updated in
            self?.snapshot = updated
            self?.render()
        }
    }

    private func render() {
        // Highlight summary pill subtly while in locations selector mode
        summaryPill?.backgroundColor = (mode == .locations)
            ? TBStyle.pillBackgroundActive
            : TBStyle.pillBackground

        if let s = snapshot {
            let desc = TempsWMOHelper.description(for: s.conditionWmoCode)
            summaryTitleLabel?.stringValue = String(format: "%@ · %.1f°", s.cityName, s.temperature)

            if mode == .locations {
                summarySubLabel?.stringValue = "Tria una ubicació (toca per hores)"
                summarySubLabel?.textColor = TBStyle.accentBlue
            } else if let xema = s.xemaInfo, xema.isActiveOverride {
                let shortStation = xema.stationName.split(separator: "-").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? xema.stationCode
                summarySubLabel?.stringValue = "\(desc) · XEMA (\(shortStation))"
                summarySubLabel?.textColor = TBStyle.accentGreen
            } else {
                summarySubLabel?.stringValue = "\(desc) · \(s.activeModelSummary)"
                summarySubLabel?.textColor = TBStyle.secondaryText
            }

            if let minT = s.tempMinToday, let maxT = s.tempMaxToday {
                statsTopLabel?.stringValue = String(format: "↓%.0f° ↑%.0f°", minT, maxT)
            } else {
                statsTopLabel?.stringValue = String(format: "Sens %.0f°", s.apparentTemperature)
            }
            statsBottomLabel?.stringValue = String(format: "%.0f km/h · %d%%", s.windSpeedKmh, s.humidityPercent)
        } else {
            summaryTitleLabel?.stringValue = cityNameFallback
            summarySubLabel?.stringValue = (mode == .locations) ? "Tria una ubicació" : "Sense dades encara"
        }

        guard let stack = middleStack else { return }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if let scroll = middleScroll {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        switch mode {
        case .hourly:
            renderHourly(into: stack)
        case .locations:
            renderLocations(into: stack)
        }
    }

    private func renderHourly(into stack: NSStackView) {
        guard let s = snapshot else { return }
        for point in s.hourly.prefix(14) {
            let pill = TBPillContainerView()
            let hLbl = TBStyle.makeLabel(point.hourLabel, font: NSFont.systemFont(ofSize: 8.0, weight: .medium), color: TBStyle.secondaryText, alignment: .center)
            let tLbl = TBStyle.makeLabel(String(format: "%.0f°", point.temperature), font: TBStyle.monoFont(size: 10.5, weight: .semibold), color: .white, alignment: .center)

            let icon = NSImageView(
                image: TBStyle.symbolImage(
                    TempsWMOHelper.symbolName(for: point.weatherCode, isDay: point.isDay),
                    pointSize: 10.5,
                    color: TempsWMOHelper.symbolColor(for: point.weatherCode, isDay: point.isDay)
                ) ?? NSImage()
            )
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.widthAnchor.constraint(equalToConstant: 14).isActive = true

            let topRow = NSStackView(views: [icon, tLbl])
            topRow.orientation = .horizontal
            topRow.spacing = 2
            topRow.alignment = .centerY
            topRow.translatesAutoresizingMaskIntoConstraints = false

            let vStack = NSStackView(views: [topRow, hLbl])
            vStack.orientation = .vertical
            vStack.spacing = -1
            vStack.alignment = .centerX
            vStack.translatesAutoresizingMaskIntoConstraints = false

            if point.precipProbability >= 20 {
                let rainAttr = NSMutableAttributedString(
                    string: point.hourLabel,
                    attributes: [.font: NSFont.systemFont(ofSize: 7.5, weight: .medium), .foregroundColor: TBStyle.secondaryText]
                )
                rainAttr.append(NSAttributedString(
                    string: " \(point.precipProbability)%",
                    attributes: [.font: TBStyle.monoFont(size: 7.5, weight: .semibold), .foregroundColor: TBStyle.accentBlue]
                ))
                hLbl.attributedStringValue = rainAttr
            }

            pill.addSubview(vStack)
            NSLayoutConstraint.activate([
                vStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 6),
                vStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
                vStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            stack.addArrangedSubview(pill)
        }
    }

    private func renderLocations(into stack: NSStackView) {
        let opts = configStore.config.weather
        locationChoices.removeAll()

        // Determine active location ID so we exclude it from the picker list
        let activeID: String?
        if let sel = opts.selectedLocationID, opts.savedLocations.contains(where: { $0.id == sel }) {
            activeID = sel
        } else if opts.useCurrentLocation {
            activeID = nil
        } else {
            activeID = opts.savedLocations.first?.id
        }

        var missingTargets: [(key: String, latitude: Double, longitude: Double)] = []

        func addChoice(id: String?, cacheKey: String, primaryTitle: String, secondarySubtitle: String?, isGPS: Bool, lat: Double?, lon: Double?) {
            let tag = locationChoices.count
            locationChoices.append(id)

            let preview = TempsWeatherEngine.shared.cachedQuickPreview(for: cacheKey)
            if preview == nil, let lat = lat, let lon = lon {
                missingTargets.append((cacheKey, lat, lon))
            }

            let pill = TBPillContainerView(
                backgroundColor: TBStyle.pillBackground,
                cornerRadius: TBStyle.pillCornerRadius
            )
            pill.identifier = NSUserInterfaceItemIdentifier("\(tag)")
            pill.layer?.masksToBounds = true

            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .centerY
            row.translatesAutoresizingMaskIntoConstraints = false

            if isGPS {
                let icon = NSImageView(
                    image: TBStyle.symbolImage("location.fill", pointSize: 10.5, weight: .semibold, color: TBStyle.accentBlue) ?? NSImage()
                )
                icon.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    icon.widthAnchor.constraint(equalToConstant: 12),
                    icon.heightAnchor.constraint(equalToConstant: 12)
                ])
                row.addArrangedSubview(icon)
            }

            if let subtitle = secondarySubtitle {
                let top = TBStyle.makeLabel(
                    primaryTitle,
                    font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                    color: .white,
                    alignment: .left
                )
                let bottom = TBStyle.makeLabel(
                    subtitle,
                    font: NSFont.systemFont(ofSize: 7.5, weight: .medium),
                    color: TBStyle.secondaryText,
                    alignment: .left
                )
                let vStack = NSStackView(views: [top, bottom])
                vStack.orientation = .vertical
                vStack.spacing = -1
                vStack.alignment = .leading
                vStack.translatesAutoresizingMaskIntoConstraints = false
                row.addArrangedSubview(vStack)
            } else {
                let titleLabel = TBStyle.makeLabel(
                    primaryTitle,
                    font: NSFont.systemFont(ofSize: 11, weight: .medium),
                    color: .white,
                    alignment: .left
                )
                row.addArrangedSubview(titleLabel)
            }

            if let preview = preview {
                let wIcon = NSImageView(
                    image: TBStyle.symbolImage(
                        TempsWMOHelper.symbolName(for: preview.weatherCode, isDay: preview.isDay),
                        pointSize: 9.5,
                        color: TempsWMOHelper.symbolColor(for: preview.weatherCode, isDay: preview.isDay)
                    ) ?? NSImage()
                )
                wIcon.translatesAutoresizingMaskIntoConstraints = false
                wIcon.widthAnchor.constraint(equalToConstant: 12).isActive = true

                let tempLbl = TBStyle.makeLabel(
                    String(format: "%.0f°", preview.temperature),
                    font: TBStyle.monoFont(size: 10, weight: .semibold),
                    color: NSColor(white: 0.88, alpha: 1.0),
                    alignment: .right
                )
                let tempGroup = NSStackView(views: [wIcon, tempLbl])
                tempGroup.orientation = .horizontal
                tempGroup.spacing = 2
                tempGroup.alignment = .centerY
                tempGroup.translatesAutoresizingMaskIntoConstraints = false
                row.addArrangedSubview(tempGroup)
            }

            pill.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                row.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                row.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])

            let click = NSClickGestureRecognizer(target: self, action: #selector(locationPillTapped(_:)))
            pill.addGestureRecognizer(click)

            stack.addArrangedSubview(pill)
        }

        if opts.useCurrentLocation && activeID != nil {
            let coord = currentLocationProvider()
            if let placeName = currentPlaceNameProvider(), !placeName.isEmpty {
                addChoice(
                    id: nil,
                    cacheKey: "__current__",
                    primaryTitle: placeName,
                    secondarySubtitle: "Ubicació actual",
                    isGPS: true,
                    lat: coord?.latitude,
                    lon: coord?.longitude
                )
            } else {
                addChoice(
                    id: nil,
                    cacheKey: "__current__",
                    primaryTitle: "Ubicació actual",
                    secondarySubtitle: nil,
                    isGPS: true,
                    lat: coord?.latitude,
                    lon: coord?.longitude
                )
            }
        }

        for loc in opts.savedLocations where loc.id != activeID {
            addChoice(
                id: loc.id,
                cacheKey: loc.id,
                primaryTitle: loc.name,
                secondarySubtitle: nil,
                isGPS: false,
                lat: loc.latitude,
                lon: loc.longitude
            )
        }

        if locationChoices.isEmpty {
            let empty = TBStyle.makeLabel(
                "Afegeix més ciutats a TBTools",
                font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                color: TBStyle.secondaryText
            )
            stack.addArrangedSubview(empty)
        }

        if !missingTargets.isEmpty && !isLoadingPreviews {
            isLoadingPreviews = true
            Task { [weak self] in
                _ = await TempsWeatherEngine.shared.fetchQuickPreviews(for: missingTargets)
                await MainActor.run {
                    guard let self = self else { return }
                    self.isLoadingPreviews = false
                    if !self.isStopped && self.mode == .locations {
                        self.render()
                    }
                }
            }
        }
    }
}
