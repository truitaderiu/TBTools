import Foundation
import Combine

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case openApps
    case media
    case pomodoro
    case quickActions
    case volumeBrightness
    case systemStats
    case network
    case date
    case weather
    case battery
    case clock

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openApps: return "Apps obertes"
        case .media: return "Multimèdia"
        case .pomodoro: return "Pomodoro / Temporitzador"
        case .quickActions: return "Controls ràpids"
        case .volumeBrightness: return "Volum i brillantor"
        case .systemStats: return "CPU i RAM"
        case .network: return "Wi-Fi / Xarxa"
        case .date: return "Data curta"
        case .weather: return "Temps / Clima"
        case .battery: return "Bateria"
        case .clock: return "Rellotge i zona horària"
        }
    }

    var shortDescription: String {
        switch self {
        case .openApps: return "Icones de les aplicacions obertes amb indicador d'app activa."
        case .media: return "Controls de reproducció i títol actual (MediaRemote)."
        case .pomodoro: return "Toc per iniciar/pausar; pulsació llarga per reiniciar o canviar fase."
        case .quickActions: return "Cafeïna, bloqueig de pantalla, captura i alternador de Touch Bar."
        case .volumeBrightness: return "Lliscadors compactes de volum (amb silenci) i brillantor."
        case .systemStats: return "Ús en temps real de CPU i memòria RAM."
        case .network: return "Estat de la connexió i velocitat de baixada/pujada en directe."
        case .date: return "Data compacta en català o format numèric."
        case .weather: return "Temperatura i previsió amb el motor multimodel de Temps (AROME HD, ICON-EU, ECMWF + XEMA)."
        case .battery: return "Percentatge i estat de càrrega de la bateria."
        case .clock: return "Hora precisa amb segons i zona horària en petit."
        }
    }

    var systemImage: String {
        switch self {
        case .openApps: return "square.grid.2x2"
        case .media: return "play.circle"
        case .pomodoro: return "timer"
        case .quickActions: return "bolt.circle"
        case .volumeBrightness: return "slider.horizontal.3"
        case .systemStats: return "cpu"
        case .network: return "wifi"
        case .date: return "calendar"
        case .weather: return "cloud.sun.fill"
        case .battery: return "battery.100"
        case .clock: return "clock"
        }
    }
}

enum PresentationMode: String, Codable, CaseIterable, Identifiable {
    case full
    case controlStripButton

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .full: return "Mode complet (substitueix la barra)"
        case .controlStripButton: return "Botó al Control Strip"
        }
    }
}

enum CloseButtonStyle: String, Codable, CaseIterable, Identifiable {
    case compact
    case hidden

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .compact: return "Minúscul (× discret)"
        case .hidden: return "Amagat"
        }
    }
}

enum TimezoneDisplayStyle: String, Codable, CaseIterable, Identifiable {
    case abbreviation
    case utcOffset
    case both

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .abbreviation: return "Abreviatura (CET)"
        case .utcOffset: return "Desplaçament (UTC+1)"
        case .both: return "Tots dos (CET · UTC+1)"
        }
    }
}

enum DateFormatStyle: String, Codable, CaseIterable, Identifiable {
    case catalanShort
    case numericShort
    case weekdayDay

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .catalanShort: return "Dg 20 Des"
        case .numericShort: return "20/12"
        case .weekdayDay: return "Dg 20"
        }
    }
}

struct WidgetEntry: Codable, Equatable, Identifiable {
    var kind: WidgetKind
    var isEnabled: Bool

    var id: WidgetKind { kind }
}

struct OpenAppsOptions: Codable, Equatable {
    var includeFinder: Bool = true
    var hideActiveOnTap: Bool = true
    var iconSize: Double = 22
    var showActiveDot: Bool = true

    enum CodingKeys: String, CodingKey {
        case includeFinder, hideActiveOnTap, iconSize, showActiveDot
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        includeFinder = try c.decodeIfPresent(Bool.self, forKey: .includeFinder) ?? true
        hideActiveOnTap = try c.decodeIfPresent(Bool.self, forKey: .hideActiveOnTap) ?? true
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? 22
        showActiveDot = try c.decodeIfPresent(Bool.self, forKey: .showActiveDot) ?? true
    }
}

struct ClockOptions: Codable, Equatable {
    var use24Hour: Bool = true
    var showSeconds: Bool = true
    var showDST: Bool = true
    var timezoneStyle: TimezoneDisplayStyle = .abbreviation
    var primaryTimeZoneID: String = ""
    var secondaryTimeZoneID: String = "UTC"

    enum CodingKeys: String, CodingKey {
        case use24Hour, showSeconds, showDST, timezoneStyle, primaryTimeZoneID, secondaryTimeZoneID
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        use24Hour = try c.decodeIfPresent(Bool.self, forKey: .use24Hour) ?? true
        showSeconds = try c.decodeIfPresent(Bool.self, forKey: .showSeconds) ?? true
        showDST = try c.decodeIfPresent(Bool.self, forKey: .showDST) ?? true
        timezoneStyle = try c.decodeIfPresent(TimezoneDisplayStyle.self, forKey: .timezoneStyle) ?? .abbreviation
        primaryTimeZoneID = try c.decodeIfPresent(String.self, forKey: .primaryTimeZoneID) ?? ""
        secondaryTimeZoneID = try c.decodeIfPresent(String.self, forKey: .secondaryTimeZoneID) ?? "UTC"
    }
}

struct DateOptions: Codable, Equatable {
    var format: DateFormatStyle = .catalanShort

    enum CodingKeys: String, CodingKey {
        case format
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(DateFormatStyle.self, forKey: .format) ?? .catalanShort
    }
}

struct BatteryOptions: Codable, Equatable {
    var showPercentage: Bool = true

    enum CodingKeys: String, CodingKey {
        case showPercentage
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showPercentage = try c.decodeIfPresent(Bool.self, forKey: .showPercentage) ?? true
    }
}

struct SystemStatsOptions: Codable, Equatable {
    var showCPU: Bool = true
    var showRAM: Bool = true
    var refreshInterval: Double = 2.0

    enum CodingKeys: String, CodingKey {
        case showCPU, showRAM, refreshInterval
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showCPU = try c.decodeIfPresent(Bool.self, forKey: .showCPU) ?? true
        showRAM = try c.decodeIfPresent(Bool.self, forKey: .showRAM) ?? true
        refreshInterval = try c.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 2.0
    }
}

struct NetworkOptions: Codable, Equatable {
    var showSpeed: Bool = true

    enum CodingKeys: String, CodingKey {
        case showSpeed
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showSpeed = try c.decodeIfPresent(Bool.self, forKey: .showSpeed) ?? true
    }
}

struct SavedWeatherLocation: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
}

struct WeatherOptions: Codable, Equatable {
    var useCurrentLocation: Bool = true
    var savedLocations: [SavedWeatherLocation] = [
        SavedWeatherLocation(id: "barcelona", name: "Barcelona", latitude: 41.3874, longitude: 2.1686)
    ]
    var selectedLocationID: String? = nil
    var xemaOverrideEnabled: Bool = true
    var refreshMinutes: Int = 15

    enum CodingKeys: String, CodingKey {
        case useCurrentLocation, savedLocations, selectedLocationID, xemaOverrideEnabled, refreshMinutes
        // Legacy v1.2 migration keys
        case cityName, latitude, longitude
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        useCurrentLocation = try c.decodeIfPresent(Bool.self, forKey: .useCurrentLocation) ?? true
        selectedLocationID = try c.decodeIfPresent(String.self, forKey: .selectedLocationID)
        xemaOverrideEnabled = try c.decodeIfPresent(Bool.self, forKey: .xemaOverrideEnabled) ?? true
        refreshMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 15

        if let existing = try c.decodeIfPresent([SavedWeatherLocation].self, forKey: .savedLocations), !existing.isEmpty {
            savedLocations = existing
        } else {
            let legacyName = try c.decodeIfPresent(String.self, forKey: .cityName) ?? "Barcelona"
            let legacyLat = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? 41.3874
            let legacyLon = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? 2.1686
            let slug = legacyName.lowercased().replacingOccurrences(of: " ", with: "-")
            savedLocations = [
                SavedWeatherLocation(id: slug.isEmpty ? "barcelona" : slug, name: legacyName, latitude: legacyLat, longitude: legacyLon)
            ]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(useCurrentLocation, forKey: .useCurrentLocation)
        try c.encode(savedLocations, forKey: .savedLocations)
        try c.encodeIfPresent(selectedLocationID, forKey: .selectedLocationID)
        try c.encode(xemaOverrideEnabled, forKey: .xemaOverrideEnabled)
        try c.encode(refreshMinutes, forKey: .refreshMinutes)
    }
}

struct MediaOptions: Codable, Equatable {
    var showTitle: Bool = true
    var maxTitleWidth: Double = 110

    enum CodingKeys: String, CodingKey {
        case showTitle, maxTitleWidth
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showTitle = try c.decodeIfPresent(Bool.self, forKey: .showTitle) ?? true
        maxTitleWidth = try c.decodeIfPresent(Double.self, forKey: .maxTitleWidth) ?? 110
    }
}

struct VolumeBrightnessOptions: Codable, Equatable {
    var showVolume: Bool = true
    var showBrightness: Bool = true

    enum CodingKeys: String, CodingKey {
        case showVolume, showBrightness
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showVolume = try c.decodeIfPresent(Bool.self, forKey: .showVolume) ?? true
        showBrightness = try c.decodeIfPresent(Bool.self, forKey: .showBrightness) ?? true
    }
}

struct QuickActionsOptions: Codable, Equatable {
    var showCaffeinate: Bool = true
    var showLock: Bool = true
    var showScreenshot: Bool = true
    var showToggleNative: Bool = true

    enum CodingKeys: String, CodingKey {
        case showCaffeinate, showLock, showScreenshot, showToggleNative
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showCaffeinate = try c.decodeIfPresent(Bool.self, forKey: .showCaffeinate) ?? true
        showLock = try c.decodeIfPresent(Bool.self, forKey: .showLock) ?? true
        showScreenshot = try c.decodeIfPresent(Bool.self, forKey: .showScreenshot) ?? true
        showToggleNative = try c.decodeIfPresent(Bool.self, forKey: .showToggleNative) ?? true
    }
}

struct PomodoroOptions: Codable, Equatable {
    var workMinutes: Int = 25
    var breakMinutes: Int = 5
    var playSound: Bool = true

    enum CodingKeys: String, CodingKey {
        case workMinutes, breakMinutes, playSound
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workMinutes = try c.decodeIfPresent(Int.self, forKey: .workMinutes) ?? 25
        breakMinutes = try c.decodeIfPresent(Int.self, forKey: .breakMinutes) ?? 5
        playSound = try c.decodeIfPresent(Bool.self, forKey: .playSound) ?? true
    }
}

struct AppConfig: Codable, Equatable {
    var presentationMode: PresentationMode = .full
    var keepMacControlStrip: Bool = true
    var showCloseButton: Bool = false
    var closeButtonStyle: CloseButtonStyle = .compact
    var launchAtLogin: Bool = false

    var widgets: [WidgetEntry] = AppConfig.defaultWidgets

    var openApps: OpenAppsOptions = OpenAppsOptions()
    var clock: ClockOptions = ClockOptions()
    var date: DateOptions = DateOptions()
    var weather: WeatherOptions = WeatherOptions()
    var battery: BatteryOptions = BatteryOptions()
    var systemStats: SystemStatsOptions = SystemStatsOptions()
    var network: NetworkOptions = NetworkOptions()
    var media: MediaOptions = MediaOptions()
    var volumeBrightness: VolumeBrightnessOptions = VolumeBrightnessOptions()
    var quickActions: QuickActionsOptions = QuickActionsOptions()
    var pomodoro: PomodoroOptions = PomodoroOptions()

    static let defaultWidgets: [WidgetEntry] = [
        WidgetEntry(kind: .openApps, isEnabled: true),
        WidgetEntry(kind: .media, isEnabled: false),
        WidgetEntry(kind: .pomodoro, isEnabled: false),
        WidgetEntry(kind: .quickActions, isEnabled: false),
        WidgetEntry(kind: .volumeBrightness, isEnabled: false),
        WidgetEntry(kind: .systemStats, isEnabled: false),
        WidgetEntry(kind: .network, isEnabled: false),
        WidgetEntry(kind: .date, isEnabled: false),
        WidgetEntry(kind: .weather, isEnabled: true),
        WidgetEntry(kind: .battery, isEnabled: true),
        WidgetEntry(kind: .clock, isEnabled: true)
    ]

    static let `default` = AppConfig()

    enum CodingKeys: String, CodingKey {
        case presentationMode, keepMacControlStrip, showCloseButton, closeButtonStyle, launchAtLogin
        case widgets
        case openApps, clock, date, weather, battery, systemStats, network, media, volumeBrightness, quickActions, pomodoro
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        presentationMode = try c.decodeIfPresent(PresentationMode.self, forKey: .presentationMode) ?? .full
        keepMacControlStrip = try c.decodeIfPresent(Bool.self, forKey: .keepMacControlStrip) ?? true
        showCloseButton = try c.decodeIfPresent(Bool.self, forKey: .showCloseButton) ?? false
        closeButtonStyle = try c.decodeIfPresent(CloseButtonStyle.self, forKey: .closeButtonStyle) ?? .compact
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false

        var loadedWidgets = try c.decodeIfPresent([WidgetEntry].self, forKey: .widgets) ?? AppConfig.defaultWidgets
        let existingKinds = Set(loadedWidgets.map(\.kind))
        for entry in AppConfig.defaultWidgets where !existingKinds.contains(entry.kind) {
            if entry.kind == .weather, let batIdx = loadedWidgets.firstIndex(where: { $0.kind == .battery }) {
                loadedWidgets.insert(entry, at: batIdx)
            } else {
                loadedWidgets.append(entry)
            }
        }
        var seen = Set<WidgetKind>()
        widgets = loadedWidgets.filter { seen.insert($0.kind).inserted }

        openApps = try c.decodeIfPresent(OpenAppsOptions.self, forKey: .openApps) ?? OpenAppsOptions()
        clock = try c.decodeIfPresent(ClockOptions.self, forKey: .clock) ?? ClockOptions()
        date = try c.decodeIfPresent(DateOptions.self, forKey: .date) ?? DateOptions()
        weather = try c.decodeIfPresent(WeatherOptions.self, forKey: .weather) ?? WeatherOptions()
        battery = try c.decodeIfPresent(BatteryOptions.self, forKey: .battery) ?? BatteryOptions()
        systemStats = try c.decodeIfPresent(SystemStatsOptions.self, forKey: .systemStats) ?? SystemStatsOptions()
        network = try c.decodeIfPresent(NetworkOptions.self, forKey: .network) ?? NetworkOptions()
        media = try c.decodeIfPresent(MediaOptions.self, forKey: .media) ?? MediaOptions()
        volumeBrightness = try c.decodeIfPresent(VolumeBrightnessOptions.self, forKey: .volumeBrightness) ?? VolumeBrightnessOptions()
        quickActions = try c.decodeIfPresent(QuickActionsOptions.self, forKey: .quickActions) ?? QuickActionsOptions()
        pomodoro = try c.decodeIfPresent(PomodoroOptions.self, forKey: .pomodoro) ?? PomodoroOptions()
    }
}

final class ConfigStore: ObservableObject {
    @Published var config: AppConfig {
        didSet {
            guard !isLoading else { return }
            save()
            onChange?(config)
        }
    }

    var onChange: ((AppConfig) -> Void)?

    let configDirectoryURL: URL
    let configFileURL: URL

    private var isLoading = false

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.configDirectoryURL = appSupport.appendingPathComponent("TBTools", isDirectory: true)
        self.configFileURL = configDirectoryURL.appendingPathComponent("config.json")
        self.config = AppConfig.default
        load()
    }

    func load() {
        isLoading = true
        defer { isLoading = false }

        do {
            try FileManager.default.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: configFileURL.path) {
                let data = try Data(contentsOf: configFileURL)
                let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
                config = decoded
            } else {
                config = AppConfig.default
                save()
            }
        } catch {
            NSLog("TBTools: error carregant config.json: \(error.localizedDescription)")
            config = AppConfig.default
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: configFileURL, options: .atomic)
        } catch {
            NSLog("TBTools: error desant config.json: \(error.localizedDescription)")
        }
    }

    func resetToDefaults() {
        config = AppConfig.default
    }

    func isWidgetEnabled(_ kind: WidgetKind) -> Bool {
        config.widgets.first(where: { $0.kind == kind })?.isEnabled ?? false
    }

    func setWidgetEnabled(_ kind: WidgetKind, _ enabled: Bool) {
        if let idx = config.widgets.firstIndex(where: { $0.kind == kind }) {
            config.widgets[idx].isEnabled = enabled
        }
    }

    func moveWidget(from source: IndexSet, to destination: Int) {
        config.widgets.move(fromOffsets: source, toOffset: destination)
    }

    func moveWidget(at index: Int, offset: Int) {
        let newIndex = index + offset
        guard config.widgets.indices.contains(index), config.widgets.indices.contains(newIndex) else { return }
        config.widgets.swapAt(index, newIndex)
    }

    // MARK: - Weather Locations

    func selectWeatherLocation(_ id: String?) {
        config.weather.selectedLocationID = id
    }

    func addWeatherLocation(_ city: TempsCityResult) {
        let duplicate = config.weather.savedLocations.first { existing in
            let sameCoords = abs(existing.latitude - city.latitude) < 0.02 && abs(existing.longitude - city.longitude) < 0.02
            let sameName = existing.name.caseInsensitiveCompare(city.name) == .orderedSame
            return sameCoords || sameName
        }
        if let existing = duplicate {
            config.weather.selectedLocationID = existing.id
            return
        }
        let loc = SavedWeatherLocation(
            id: city.id,
            name: city.name,
            latitude: city.latitude,
            longitude: city.longitude
        )
        config.weather.savedLocations.append(loc)
        config.weather.selectedLocationID = loc.id
    }

    func removeWeatherLocation(id: String) {
        if config.weather.savedLocations.count <= 1 && !config.weather.useCurrentLocation {
            return
        }
        config.weather.savedLocations.removeAll { $0.id == id }
        if config.weather.selectedLocationID == id {
            config.weather.selectedLocationID = config.weather.useCurrentLocation
                ? nil
                : config.weather.savedLocations.first?.id
        }
    }

    func moveWeatherLocation(at index: Int, offset: Int) {
        let newIndex = index + offset
        guard config.weather.savedLocations.indices.contains(index),
              config.weather.savedLocations.indices.contains(newIndex) else { return }
        config.weather.savedLocations.swapAt(index, newIndex)
    }
}
