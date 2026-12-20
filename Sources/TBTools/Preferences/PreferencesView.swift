import SwiftUI
import AppKit

final class PreferencesUIState: ObservableObject {
    @Published var selectedKind: WidgetKind? = .weather
    @Published var selectedTab: Int = 0
}

final class TouchBarUIState: ObservableObject {
    @Published var isPresented: Bool = false
}

final class WeatherSearchState: ObservableObject {
    @Published var query: String = "" {
        didSet {
            guard query != oldValue else { return }
            scheduleDebouncedSearch()
        }
    }
    @Published var results: [TempsCityResult] = []
    @Published var isSearching: Bool = false
    @Published var statusMessage: String? = nil

    private var debounceWorkItem: DispatchWorkItem?
    private var activeSearchTask: Task<Void, Never>?

    func clear() {
        debounceWorkItem?.cancel()
        activeSearchTask?.cancel()
        query = ""
        results = []
        isSearching = false
        statusMessage = nil
    }

    private func scheduleDebouncedSearch() {
        debounceWorkItem?.cancel()
        activeSearchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 {
            results = []
            isSearching = false
            statusMessage = nil
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.searchNow(showShortQueryHint: false)
        }
        debounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func searchNow(showShortQueryHint: Bool = true) {
        debounceWorkItem?.cancel()
        activeSearchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            isSearching = false
            statusMessage = showShortQueryHint ? "Escriu almenys 2 lletres per cercar." : nil
            return
        }

        isSearching = true
        statusMessage = nil

        activeSearchTask = Task { [weak self] in
            do {
                let found = try await TempsWeatherEngine.shared.searchCities(query: trimmed)
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self = self else { return }
                    self.isSearching = false
                    self.results = found
                    self.statusMessage = found.isEmpty ? "No s'ha trobat cap ciutat per «\(trimmed)»." : nil
                }
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self = self else { return }
                    self.isSearching = false
                    self.results = []
                    self.statusMessage = "Error cercant ciutats: \(error.localizedDescription)"
                }
            }
        }
    }
}

struct PreferencesView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var uiState: PreferencesUIState
    @ObservedObject var permissions: PermissionsManager
    @ObservedObject var touchBarState: TouchBarUIState
    @ObservedObject var weatherSearch: WeatherSearchState

    var onToggleTouchBar: () -> Void
    var onQuitApp: () -> Void

    private let commonTimeZones: [(label: String, id: String)] = [
        ("Sistema (automàtica)", ""),
        ("Barcelona / Madrid (Europe/Madrid)", "Europe/Madrid"),
        ("UTC", "UTC"),
        ("Londres (Europe/London)", "Europe/London"),
        ("París / Berlín (Europe/Paris)", "Europe/Paris"),
        ("Nova York (America/New_York)", "America/New_York"),
        ("Los Angeles (America/Los_Angeles)", "America/Los_Angeles"),
        ("Tòquio (Asia/Tokyo)", "Asia/Tokyo"),
        ("Cap", "__NONE__")
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            TabView(selection: $uiState.selectedTab) {
                widgetsTab
                    .tabItem {
                        Label("Widgets", systemImage: "square.grid.2x2")
                    }
                    .tag(0)

                generalTab
                    .tabItem {
                        Label("General", systemImage: "gearshape")
                    }
                    .tag(1)

                permissionsTab
                    .tabItem {
                        Label("Permisos", systemImage: "location.circle")
                    }
                    .tag(2)
            }
            .padding(12)
        }
        .frame(minWidth: 700, minHeight: 520)
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
            } else {
                Image(systemName: "rectangle.bottomthird.inset.filled")
                    .font(.title2)
                    .foregroundColor(.accentColor)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("TBTools")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(touchBarState.isPresented ? Color.green : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(touchBarState.isPresented ? "Activa a la Touch Bar" : "Mostrant Touch Bar nativa")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                onToggleTouchBar()
            } label: {
                Text(touchBarState.isPresented ? "Mostrar nativa (⌃⌥⌘T)" : "Mostrar TBTools (⌃⌥⌘T)")
            }

            Button(role: .destructive) {
                onQuitApp()
            } label: {
                Text("Surt de TBTools")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Widgets Tab

    private var widgetsTab: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ordre i visibilitat")
                    .font(.headline)

                List(selection: $uiState.selectedKind) {
                    ForEach(Array(store.config.widgets.enumerated()), id: \.element.kind) { index, entry in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { entry.isEnabled },
                                set: { store.setWidgetEnabled(entry.kind, $0) }
                            ))
                            .toggleStyle(.checkbox)
                            .labelsHidden()

                            Image(systemName: entry.kind.systemImage)
                                .foregroundColor(entry.isEnabled ? .accentColor : .secondary)
                                .frame(width: 18)

                            Text(entry.kind.displayName)
                                .foregroundColor(entry.isEnabled ? .primary : .secondary)

                            Spacer()

                            HStack(spacing: 2) {
                                Button {
                                    store.moveWidget(at: index, offset: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)

                                Button {
                                    store.moveWidget(at: index, offset: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == store.config.widgets.count - 1)
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(entry.kind)
                    }
                    .onMove { source, destination in
                        store.moveWidget(from: source, to: destination)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))

                Text("Toca un widget a la Touch Bar per obrir-ne el desplegable. Els desactivats aturen els seus temporitzadors.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(width: 295)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                if let kind = uiState.selectedKind {
                    HStack(spacing: 8) {
                        Image(systemName: kind.systemImage)
                            .font(.title2)
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.displayName)
                                .font(.title3.weight(.semibold))
                            Text(kind.shortDescription)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Divider()

                    Form {
                        widgetOptionsView(for: kind)
                    }
                    .formStyle(.grouped)
                } else {
                    Text("Selecciona un widget per configurar-ne les opcions.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func widgetOptionsView(for kind: WidgetKind) -> some View {
        switch kind {
        case .openApps:
            Toggle("Incloure Finder", isOn: $store.config.openApps.includeFinder)
            Toggle("Amagar l'app activa en tornar-la a tocar", isOn: $store.config.openApps.hideActiveOnTap)
            Toggle("Mostrar punt indicador sota l'app activa", isOn: $store.config.openApps.showActiveDot)
            Slider(value: $store.config.openApps.iconSize, in: 16...26, step: 1) {
                Text("Mida de les icones: \(Int(store.config.openApps.iconSize)) px")
            }
            Text("Mantén premuda la icona d'una app per obrir-ne una finestra nova (⌘N).")
                .font(.caption)
                .foregroundColor(.secondary)

        case .clock:
            Toggle("Format 24 hores", isOn: $store.config.clock.use24Hour)
            Toggle("Mostrar segons", isOn: $store.config.clock.showSeconds)
            Toggle("Mostrar estat DST (on/off)", isOn: $store.config.clock.showDST)
            Picker("Estil zona horària", selection: $store.config.clock.timezoneStyle) {
                ForEach(TimezoneDisplayStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            Picker("Zona horària principal", selection: $store.config.clock.primaryTimeZoneID) {
                ForEach(commonTimeZones.filter { $0.id != "__NONE__" }, id: \.id) { tz in
                    Text(tz.label).tag(tz.id)
                }
            }
            Picker("Zona horària secundària (al desplegable)", selection: Binding(
                get: { store.config.clock.secondaryTimeZoneID.isEmpty ? "__NONE__" : store.config.clock.secondaryTimeZoneID },
                set: { store.config.clock.secondaryTimeZoneID = ($0 == "__NONE__") ? "" : $0 }
            )) {
                ForEach(commonTimeZones.filter { $0.id != "" }, id: \.id) { tz in
                    Text(tz.label).tag(tz.id)
                }
            }

        case .date:
            Picker("Format de data", selection: $store.config.date.format) {
                ForEach(DateFormatStyle.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            Text("Toca la data a la Touch Bar per obrir el calendari horitzontal desplaçable (±30 dies) amb el vermell d'Apple Calendar.")
                .font(.caption)
                .foregroundColor(.secondary)

        case .weather:
            Section("Ubicacions desades") {
                Toggle("Incloure «Ubicació actual» (GPS / Wi-Fi)", isOn: $store.config.weather.useCurrentLocation)

                if store.config.weather.useCurrentLocation {
                    HStack {
                        Button {
                            store.selectWeatherLocation(nil)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.config.weather.selectedLocationID == nil ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(store.config.weather.selectedLocationID == nil ? .accentColor : .secondary)
                                Image(systemName: "location.fill")
                                    .foregroundColor(.accentColor)
                                Text(permissions.currentPlaceName.map { "Ubicació actual (\($0))" } ?? "Ubicació actual")
                                    .font(.body.weight(store.config.weather.selectedLocationID == nil ? .semibold : .regular))
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        if store.config.weather.selectedLocationID == nil {
                            Text("Activa")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                ForEach(Array(store.config.weather.savedLocations.enumerated()), id: \.element.id) { index, loc in
                    let isSelected = (store.config.weather.selectedLocationID == loc.id)
                        || (store.config.weather.selectedLocationID == nil && !store.config.weather.useCurrentLocation && index == 0)
                    HStack(spacing: 6) {
                        Button {
                            store.selectWeatherLocation(loc.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(isSelected ? .accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(loc.name)
                                        .font(.body.weight(isSelected ? .semibold : .regular))
                                    Text(String(format: "%.2f, %.2f", loc.latitude, loc.longitude))
                                        .font(.caption2.monospaced())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        HStack(spacing: 2) {
                            Button {
                                store.moveWeatherLocation(at: index, offset: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)

                            Button {
                                store.moveWeatherLocation(at: index, offset: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == store.config.weather.savedLocations.count - 1)

                            Button {
                                store.removeWeatherLocation(id: loc.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.borderless)
                            .disabled(store.config.weather.savedLocations.count <= 1 && !store.config.weather.useCurrentLocation)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            Section("Afegir ciutat") {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                        .font(.system(size: 12, weight: .medium))

                    TextField("", text: $weatherSearch.query, prompt: Text("Cerca una ciutat (p. ex. Girona, Andorra…)"))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .onSubmit {
                            weatherSearch.searchNow()
                        }

                    if weatherSearch.isSearching {
                        ProgressView()
                            .controlSize(.small)
                    } else if !weatherSearch.query.isEmpty {
                        Button {
                            weatherSearch.clear()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )

                if let msg = weatherSearch.statusMessage, !weatherSearch.isSearching {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                ForEach(weatherSearch.results) { city in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(city.name)
                                .font(.body.weight(.medium))
                            if !city.subtitle.isEmpty {
                                Text(city.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            store.addWeatherLocation(city)
                            weatherSearch.clear()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                Text("Afegir")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("Motor Temps") {
                Toggle("Correcció en directe XEMA (Meteocat)", isOn: $store.config.weather.xemaOverrideEnabled)
                Stepper("Actualització: cada \(store.config.weather.refreshMinutes) min", value: $store.config.weather.refreshMinutes, in: 5...60, step: 5)
                Text("Dins del widget de Temps a la Touch Bar, toca el botó gran d'ubicació per alternar entre les hores i la llista d'ubicacions desades.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

        case .battery:
            Toggle("Mostrar percentatge numèric", isOn: $store.config.battery.showPercentage)
            Text("Toca la bateria a la Touch Bar per veure els watts actualitzats 4×/segon, temps restant, salut i cicles.")
                .font(.caption)
                .foregroundColor(.secondary)

        case .systemStats:
            Toggle("Mostrar CPU", isOn: $store.config.systemStats.showCPU)
            Toggle("Mostrar RAM", isOn: $store.config.systemStats.showRAM)
            Slider(value: $store.config.systemStats.refreshInterval, in: 1...10, step: 1) {
                Text("Actualització: cada \(Int(store.config.systemStats.refreshInterval)) s")
            }

        case .network:
            Text("A la barra principal es mostra només la icona de connexió. Toca-la per veure el nom de la xarxa (SSID), la IP local, la velocitat ↓/↑ i el senyal.")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("Per mostrar el nom real de la xarxa Wi-Fi cal concedir el permís d'Ubicació a la pestanya Permisos.")
                .font(.caption)
                .foregroundColor(.secondary)

        case .media:
            Toggle("Mostrar títol de la pista", isOn: $store.config.media.showTitle)
            Slider(value: $store.config.media.maxTitleWidth, in: 60...180, step: 10) {
                Text("Amplada màxima del títol: \(Int(store.config.media.maxTitleWidth)) px")
            }

        case .volumeBrightness:
            Toggle("Mostrar lliscador de brillantor", isOn: $store.config.volumeBrightness.showBrightness)
            Toggle("Mostrar lliscador de volum i silenci", isOn: $store.config.volumeBrightness.showVolume)

        case .quickActions:
            Toggle("Botó Cafeïna (evitar repòs)", isOn: $store.config.quickActions.showCaffeinate)
            Toggle("Botó Bloquejar pantalla", isOn: $store.config.quickActions.showLock)
            Toggle("Botó Captura de pantalla", isOn: $store.config.quickActions.showScreenshot)
            Toggle("Botó Alternar Touch Bar nativa", isOn: $store.config.quickActions.showToggleNative)

        case .pomodoro:
            Stepper("Treball: \(store.config.pomodoro.workMinutes) min", value: $store.config.pomodoro.workMinutes, in: 1...90)
            Stepper("Descans: \(store.config.pomodoro.breakMinutes) min", value: $store.config.pomodoro.breakMinutes, in: 1...30)
            Toggle("So en finalitzar", isOn: $store.config.pomodoro.playSound)
            Text("Un toc inicia/pausa; mantén premut per obrir els presets ràpids (15m, 25m, 50m, descans, reiniciar).")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Presentació a la Touch Bar") {
                Picker("Mode", selection: $store.config.presentationMode) {
                    ForEach(PresentationMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Mantenir els 4 controls de la dreta del Mac (brillantor, volum, captura, escriptori)", isOn: $store.config.keepMacControlStrip)
                    .disabled(store.config.presentationMode != .full)

                Picker("Botó de tancar (× a la dreta de les apps)", selection: $store.config.closeButtonStyle) {
                    ForEach(CloseButtonStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .disabled(store.config.presentationMode != .full)
            }

            Section("Sistema i dreceres") {
                Toggle("Obrir TBTools en segon pla en iniciar sessió", isOn: Binding(
                    get: { store.config.launchAtLogin },
                    set: { newValue in
                        store.config.launchAtLogin = newValue
                        LaunchAtLoginManager.setEnabled(newValue)
                    }
                ))

                LabeledContent("Drecera per alternar Touch Bar nativa") {
                    Text("⌃ ⌥ ⌘ T")
                        .font(.system(.body, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.18)))
                }

                Text("TBTools no ocupa cap icona a la barra de menús. Obre l'app TBTools des de Spotlight, Raycast o Aplicacions sempre que vulguis canviar la configuració.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Configuració JSON") {
                Text(store.configFileURL.path)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)

                HStack {
                    Button("Obrir config.json") {
                        NSWorkspace.shared.open(store.configFileURL)
                    }
                    Button("Mostrar al Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.configFileURL])
                    }
                    Spacer()
                    Button("Restablir valors per defecte") {
                        store.resetToDefaults()
                        LaunchAtLoginManager.setEnabled(store.config.launchAtLogin)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 8)
    }

    // MARK: - Permissions Tab

    private var permissionsTab: some View {
        Form {
            Section("Permisos opcionals de macOS") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: permissions.locationAuthorized ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(permissions.locationAuthorized ? .green : .orange)
                        Text("Ubicació (Localització)")
                            .font(.headline)
                        Spacer()
                        Text(permissions.locationAuthorized ? "Concedit" : "Pendent")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(permissions.locationAuthorized ? .green : .orange)
                    }
                    Text("Necessari a macOS per llegir el nom real (SSID) de la xarxa Wi-Fi i per detectar la ubicació automàtica del widget de Temps.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack {
                        if !permissions.locationAuthorized {
                            Button("Autoritzar") {
                                permissions.requestLocation()
                            }
                        }
                        Button("Obrir Configuració") {
                            permissions.openPrivacySettings("Privacy_LocationServices")
                        }
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: permissions.accessibilityAuthorized ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(permissions.accessibilityAuthorized ? .green : .orange)
                        Text("Accessibilitat")
                            .font(.headline)
                        Spacer()
                        Text(permissions.accessibilityAuthorized ? "Concedit" : "Pendent")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(permissions.accessibilityAuthorized ? .green : .orange)
                    }
                    Text("Necessari per enviar ⌘N i obrir una finestra nova quan mantens premuda la icona d'una app a la Touch Bar.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack {
                        if !permissions.accessibilityAuthorized {
                            Button("Autoritzar") {
                                permissions.requestAccessibility()
                            }
                        }
                        Button("Obrir Configuració") {
                            permissions.openPrivacySettings("Privacy_Accessibility")
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Refrescar estat") {
                        permissions.refresh()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 8)
    }
}
