import AppKit
import Foundation

// MARK: - Models

struct TempsCityResult: Identifiable, Equatable {
    let id: String
    let name: String
    let admin1: String?
    let country: String
    let latitude: Double
    let longitude: Double

    var subtitle: String {
        [admin1, country.isEmpty ? nil : country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct TempsHourlyPoint: Equatable {
    let epochSeconds: TimeInterval
    let hourLabel: String
    let temperature: Double
    let weatherCode: Int
    let isDay: Bool
    let precipProbability: Int
    let precipMm: Double
    let primarySource: String
}

struct TempsXemaInfo: Equatable {
    let stationCode: String
    let stationName: String
    let distanceKm: Double
    let altitudeMeters: Int
    let observationEpochSeconds: TimeInterval
    let isActiveOverride: Bool
    let temperatureC: Double?
}

struct TempsQuickPreview: Equatable {
    let temperature: Double
    let weatherCode: Int
    let isDay: Bool
    let fetchedAt: Date
}

struct TempsSnapshot: Equatable {
    let cityName: String
    let fetchedAt: Date
    let temperature: Double
    let apparentTemperature: Double
    let conditionWmoCode: Int
    let isDay: Bool
    let humidityPercent: Int
    let windSpeedKmh: Double
    let windGustsKmh: Double
    let tempMinToday: Double?
    let tempMaxToday: Double?
    let activeModelSummary: String
    let xemaInfo: TempsXemaInfo?
    let hourly: [TempsHourlyPoint]
    let timezoneID: String
}

// MARK: - WMO Helper (Catalan + SF Symbols)

enum TempsWMOHelper {
    static func symbolName(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        }
    }

    static func symbolColor(for code: Int, isDay: Bool) -> NSColor {
        switch code {
        case 0:
            return isDay ? TBStyle.accentAmber : NSColor(calibratedRed: 0.78, green: 0.85, blue: 1.0, alpha: 1.0)
        case 1, 2:
            return isDay ? TBStyle.accentAmber : NSColor(calibratedRed: 0.80, green: 0.84, blue: 0.94, alpha: 1.0)
        case 3, 45, 48:
            return NSColor(white: 0.82, alpha: 1.0)
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
            return TBStyle.accentBlue
        case 71, 73, 75, 77, 85, 86:
            return NSColor(calibratedRed: 0.85, green: 0.95, blue: 1.0, alpha: 1.0)
        case 95, 96, 99:
            return NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.25, alpha: 1.0)
        default:
            return .white
        }
    }

    static func description(for code: Int) -> String {
        switch code {
        case 0: return "Serè"
        case 1: return "Majoritàriament serè"
        case 2: return "Poc ennuvolat"
        case 3: return "Ennuvolat"
        case 45, 48: return "Boira"
        case 51, 53, 55: return "Plugim"
        case 56, 57: return "Plugim glaçat"
        case 61: return "Pluja feble"
        case 63: return "Pluja moderada"
        case 65: return "Pluja intensa"
        case 66, 67: return "Pluja glaçada"
        case 71, 73, 75, 77: return "Neu"
        case 80, 81, 82: return "Ruixats"
        case 85, 86: return "Xàfecs de neu"
        case 95: return "Tempesta"
        case 96, 99: return "Tempesta i pedra"
        default: return "Variable"
        }
    }
}

// MARK: - XEMA Cache Structs

private struct XemaStation: Codable {
    let code: String
    let name: String
    let municipality: String
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Int
}

private struct XemaStationCache: Codable {
    let timestamp: TimeInterval
    let stations: [XemaStation]
}

private struct XemaObservation {
    let observationEpochSeconds: TimeInterval
    let temperatureC: Double?
    let humidityPercent: Int?
    let windSpeedKmh: Double?
    let windGustsKmh: Double?
}

// MARK: - Temps Multi-Model + XEMA Engine

final class TempsWeatherEngine {
    static let shared = TempsWeatherEngine()

    private let forecastBaseURL = "https://api.open-meteo.com/v1/forecast"
    private let geocodingBaseURL = "https://geocoding-api.open-meteo.com/v1/search"
    private let xemaStationsURL = "https://analisi.transparenciacatalunya.cat/resource/yqwd-vj5e.json"
    private let xemaReadingsURL = "https://analisi.transparenciacatalunya.cat/resource/nzvn-apee.json"

    // Always put best_match FIRST (per Temps verified API contract)
    private let forecastModels = "best_match,meteofrance_arome_france_hd,icon_eu,ecmwf_ifs025"
    private let currentVars = "temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m,cloud_cover,is_day,uv_index"
    private let hourlyVars = "temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,precipitation_probability,weather_code,wind_speed_10m,wind_gusts_10m,is_day"
    private let dailyVars = "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"

    private let maxXemaElevationDiffMeters = 300
    private let xemaFreshnessMaxAgeSeconds: TimeInterval = 5400
    private let xemaMaxClockSkewSeconds: TimeInterval = 600
    private let xemaCacheTTLSeconds: TimeInterval = 24 * 3600

    private let session: URLSession
    private var memoryStations: [XemaStation]?
    private let stationCacheURL: URL
    private var quickPreviewCache: [String: TempsQuickPreview] = [:]
    private let quickPreviewTTLSeconds: TimeInterval = 600

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        cfg.httpAdditionalHeaders = ["User-Agent": "TempsTBTools/1.2 (macOS)"]
        self.session = URLSession(configuration: cfg)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("TBTools", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.stationCacheURL = dir.appendingPathComponent("xema_stations.json")
    }

    // MARK: - Public API

    func fetchWeather(
        latitude: Double,
        longitude: Double,
        cityName: String,
        xemaOverrideEnabled: Bool
    ) async throws -> TempsSnapshot {
        let forecast = try await fetchOpenMeteoForecast(lat: latitude, lon: longitude)
        let elevationMeters = (forecast["elevation"] as? NSNumber).map { Int(round($0.doubleValue)) }
        let xemaMatch = await fetchNearestXemaMatch(
            lat: latitude,
            lon: longitude,
            locationElevationMeters: elevationMeters
        )
        return fuse(
            cityName: cityName,
            forecast: forecast,
            locationElevationMeters: elevationMeters,
            xemaMatch: xemaMatch,
            xemaOverrideEnabled: xemaOverrideEnabled
        )
    }

    func searchCities(query: String) async throws -> [TempsCityResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        var comps = URLComponents(string: geocodingBaseURL)!
        comps.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "6"),
            URLQueryItem(name: "language", value: "ca"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps.url else { throw URLError(.badURL) }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            return []
        }
        return results.compactMap { item in
            guard let name = item["name"] as? String,
                  let lat = (item["latitude"] as? NSNumber)?.doubleValue,
                  let lon = (item["longitude"] as? NSNumber)?.doubleValue else { return nil }
            let idStr = (item["id"] as? NSNumber).map { "om_\($0.intValue)" } ?? "\(lat)_\(lon)"
            return TempsCityResult(
                id: idStr,
                name: name,
                admin1: item["admin1"] as? String,
                country: (item["country"] as? String) ?? "",
                latitude: lat,
                longitude: lon
            )
        }
    }

    // MARK: - Batch Quick Previews (for Location Picker Strip)

    func cachedQuickPreview(for key: String) -> TempsQuickPreview? {
        guard let item = quickPreviewCache[key] else { return nil }
        if Date().timeIntervalSince(item.fetchedAt) > quickPreviewTTLSeconds {
            return nil
        }
        return item
    }

    func fetchQuickPreviews(
        for targets: [(key: String, latitude: Double, longitude: Double)]
    ) async -> [String: TempsQuickPreview] {
        guard !targets.isEmpty else { return [:] }

        let lats = targets.map { String(format: "%.4f", $0.latitude) }.joined(separator: ",")
        let lons = targets.map { String(format: "%.4f", $0.longitude) }.joined(separator: ",")

        var comps = URLComponents(string: forecastBaseURL)!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: lats),
            URLQueryItem(name: "longitude", value: lons),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime")
        ]
        guard let url = comps.url else { return [:] }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return [:] }
            let raw = try JSONSerialization.jsonObject(with: data)
            let objects: [[String: Any]]
            if let arr = raw as? [[String: Any]] {
                objects = arr
            } else if let dict = raw as? [String: Any] {
                objects = [dict]
            } else {
                return [:]
            }

            let now = Date()
            var updated: [String: TempsQuickPreview] = [:]
            for (idx, obj) in objects.enumerated() where idx < targets.count {
                guard let cur = obj["current"] as? [String: Any],
                      let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue else { continue }
                let code = (cur["weather_code"] as? NSNumber)?.intValue ?? 0
                let isDay = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
                let preview = TempsQuickPreview(temperature: temp, weatherCode: code, isDay: isDay, fetchedAt: now)
                let key = targets[idx].key
                updated[key] = preview
                quickPreviewCache[key] = preview
            }
            return updated
        } catch {
            return [:]
        }
    }

    // MARK: - Open-Meteo Forecast

    private func fetchOpenMeteoForecast(lat: Double, lon: Double) async throws -> [String: Any] {
        var comps = URLComponents(string: forecastBaseURL)!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.5f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.5f", lon)),
            URLQueryItem(name: "models", value: forecastModels),
            URLQueryItem(name: "current", value: currentVars),
            URLQueryItem(name: "hourly", value: hourlyVars),
            URLQueryItem(name: "daily", value: dailyVars),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime")
        ]
        guard let url = comps.url else { throw URLError(.badURL) }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        return obj
    }

    // MARK: - Meteocat XEMA

    private func haversineKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let R = 6371.0088
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let r1 = lat1 * .pi / 180.0
        let r2 = lat2 * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(r1) * cos(r2) * sin(dLon / 2) * sin(dLon / 2)
        return R * 2.0 * asin(min(1.0, max(0.0, sqrt(a))))
    }

    private func loadActiveXemaStations() async -> [XemaStation] {
        if let mem = memoryStations, !mem.isEmpty {
            return mem
        }

        if let data = try? Data(contentsOf: stationCacheURL),
           let cached = try? JSONDecoder().decode(XemaStationCache.self, from: data),
           Date().timeIntervalSince1970 - cached.timestamp < xemaCacheTTLSeconds,
           !cached.stations.isEmpty {
            memoryStations = cached.stations
            return cached.stations
        }

        var comps = URLComponents(string: xemaStationsURL)!
        comps.queryItems = [
            URLQueryItem(name: "$where", value: "codi_estat_ema='2'"),
            URLQueryItem(name: "$limit", value: "500")
        ]
        guard let url = comps.url else { return [] }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                return []
            }

            var stations: [XemaStation] = []
            for row in rows {
                guard let code = (row["codi_estacio"] as? String)?.trimmingCharacters(in: .whitespaces),
                      let name = (row["nom_estacio"] as? String)?.trimmingCharacters(in: .whitespaces),
                      let latStr = row["latitud"] as? String,
                      let lonStr = row["longitud"] as? String,
                      let lat = Double(latStr),
                      let lon = Double(lonStr) else { continue }
                let altStr = (row["altitud"] as? String) ?? "0"
                let alt = Int(round(Double(altStr) ?? 0))
                let muni = ((row["nom_municipi"] as? String)?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 } ?? name
                stations.append(XemaStation(code: code, name: name, municipality: muni, latitude: lat, longitude: lon, altitudeMeters: alt))
            }

            if !stations.isEmpty {
                memoryStations = stations
                let cache = XemaStationCache(timestamp: Date().timeIntervalSince1970, stations: stations)
                if let encoded = try? JSONEncoder().encode(cache) {
                    try? encoded.write(to: stationCacheURL, options: .atomic)
                }
            }
            return stations
        } catch {
            return []
        }
    }

    private func fetchNearestXemaMatch(
        lat: Double,
        lon: Double,
        locationElevationMeters: Int?
    ) async -> (station: XemaStation, distanceKm: Double, observation: XemaObservation)? {
        // Quick Catalonia bounding box check
        guard lat >= 40.3, lat <= 43.0, lon >= -0.1, lon <= 3.5 else { return nil }

        let stations = await loadActiveXemaStations()
        guard !stations.isEmpty else { return nil }

        var bestStation: XemaStation?
        var bestHoriz = Double.infinity
        var bestEff = Double.infinity

        for st in stations {
            let horiz = haversineKm(lat, lon, st.latitude, st.longitude)
            guard horiz <= 15.0 else { continue }
            let eff: Double
            if let locElev = locationElevationMeters {
                eff = horiz + (Double(abs(st.altitudeMeters - locElev)) / 100.0) * 4.0
            } else {
                eff = horiz
            }
            if eff < bestEff || (eff == bestEff && horiz < bestHoriz) {
                bestEff = eff
                bestHoriz = horiz
                bestStation = st
            }
        }

        guard let target = bestStation else { return nil }
        if let obs = await queryXemaReadings(stationCode: target.code, hoursBack: 3) {
            return (target, bestHoriz, obs)
        }
        if let obs = await queryXemaReadings(stationCode: target.code, hoursBack: 6) {
            return (target, bestHoriz, obs)
        }
        return nil
    }

    private func queryXemaReadings(stationCode: String, hoursBack: Int) async -> XemaObservation? {
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        isoFmt.timeZone = TimeZone(secondsFromGMT: 0)
        let sinceDate = Date().addingTimeInterval(-Double(hoursBack) * 3600.0)
        let sinceStr = String(isoFmt.string(from: sinceDate).prefix(23)) // drop trailing 'Z' for Socrata floating_timestamp

        let whereClause = "codi_estacio='\(stationCode)' AND codi_variable in('30','31','32','33','34','35','46','47','48','49','50','51','53','56') AND data_lectura >= '\(sinceStr)'"

        var comps = URLComponents(string: xemaReadingsURL)!
        comps.queryItems = [
            URLQueryItem(name: "$where", value: whereClause),
            URLQueryItem(name: "$order", value: "data_lectura DESC"),
            URLQueryItem(name: "$limit", value: "60")
        ]
        guard let url = comps.url else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !rows.isEmpty else { return nil }

            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = TimeZone(secondsFromGMT: 0)
            parser.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"

            let parserNoFrac = DateFormatter()
            parserNoFrac.locale = Locale(identifier: "en_US_POSIX")
            parserNoFrac.timeZone = TimeZone(secondsFromGMT: 0)
            parserNoFrac.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

            var parsed: [(epoch: TimeInterval, variable: String, value: Double)] = []
            for r in rows {
                // NEVER filter codi_estat='V': live readings omit codi_estat (null)
                if let status = (r["codi_estat"] as? String)?.trimmingCharacters(in: .whitespaces),
                   !status.isEmpty, status != "V", status != "T" {
                    continue
                }
                guard let rawTs = (r["data_lectura"] as? String)?.trimmingCharacters(in: .whitespaces) else { continue }
                let cleanTs = rawTs.hasSuffix("Z") ? String(rawTs.dropLast()) : rawTs
                guard let date = parser.date(from: cleanTs) ?? parserNoFrac.date(from: cleanTs) else { continue }

                let val: Double?
                if let s = r["valor_lectura"] as? String {
                    val = Double(s)
                } else if let n = r["valor_lectura"] as? NSNumber {
                    val = n.doubleValue
                } else {
                    val = nil
                }
                guard let numericVal = val, !numericVal.isNaN else { continue }

                let varCode: String?
                if let s = r["codi_variable"] as? String {
                    varCode = s.trimmingCharacters(in: .whitespaces)
                } else if let n = r["codi_variable"] as? NSNumber {
                    varCode = "\(n.intValue)"
                } else {
                    varCode = nil
                }
                guard let code = varCode else { continue }
                parsed.append((date.timeIntervalSince1970, code, numericVal))
            }

            guard let latestEpoch = parsed.map(\.epoch).max() else { return nil }
            var vars: [String: Double] = [:]
            for p in parsed where p.epoch == latestEpoch && vars[p.variable] == nil {
                vars[p.variable] = p.value
            }

            // Mast-height wind fallback: 10m -> 6m -> 2m (m/s * 3.6 -> km/h)
            var wsMs: Double?
            var wgMs: Double?
            if vars["30"] != nil || vars["50"] != nil {
                wsMs = vars["30"]
                wgMs = vars["50"]
            } else if vars["48"] != nil || vars["53"] != nil {
                wsMs = vars["48"]
                wgMs = vars["53"]
            } else if vars["46"] != nil || vars["56"] != nil {
                wsMs = vars["46"]
                wgMs = vars["56"]
            }

            return XemaObservation(
                observationEpochSeconds: latestEpoch,
                temperatureC: vars["32"],
                humidityPercent: vars["33"].map { max(0, min(100, Int(round($0)))) },
                windSpeedKmh: wsMs.map { max(0, $0) * 3.6 },
                windGustsKmh: wgMs.map { max(0, $0) * 3.6 }
            )
        } catch {
            return nil
        }
    }

    // MARK: - Fusion Engine (faithful port of Temps fusionEngine.ts)

    private func numberAt(_ dict: [String: Any], key: String, index: Int) -> Double? {
        guard let arr = dict[key] as? [Any], index >= 0, index < arr.count else { return nil }
        if let num = arr[index] as? NSNumber {
            let d = num.doubleValue
            return d.isNaN ? nil : d
        }
        return nil
    }

    private func firstValid(_ values: Double?...) -> Double? {
        for v in values {
            if let v = v, !v.isNaN { return v }
        }
        return nil
    }

    private func fuse(
        cityName: String,
        forecast: [String: Any],
        locationElevationMeters: Int?,
        xemaMatch: (station: XemaStation, distanceKm: Double, observation: XemaObservation)?,
        xemaOverrideEnabled: Bool
    ) -> TempsSnapshot {
        let nowEpoch = Date().timeIntervalSince1970
        let timezoneID = (forecast["timezone"] as? String) ?? TimeZone.current.identifier
        let tz = TimeZone(identifier: timezoneID) ?? TimeZone.current

        let hourlyDict = (forecast["hourly"] as? [String: Any]) ?? [:]
        let dailyDict = (forecast["daily"] as? [String: Any]) ?? [:]
        let currentDict = (forecast["current"] as? [String: Any]) ?? [:]

        let rawTimes = (hourlyDict["time"] as? [Any]) ?? []
        let epochs: [TimeInterval] = rawTimes.compactMap { ($0 as? NSNumber)?.doubleValue }

        var currentHourIdx = 0
        for (i, ep) in epochs.enumerated() {
            if ep <= nowEpoch { currentHourIdx = i } else { break }
        }

        let hourFmt = DateFormatter()
        hourFmt.locale = Locale(identifier: "en_US_POSIX")
        hourFmt.timeZone = tz
        hourFmt.dateFormat = "HH'h'"

        var hourlyPoints: [TempsHourlyPoint] = []
        var curHourTemp: Double?
        var curHourApparent: Double?
        var curHourHumidity: Int?
        var curHourWind: Double?
        var curHourGusts: Double?
        var curHourCode: Int?
        var curHourIsDay: Bool?
        var hasFusedCurrentHourTemp = false
        var hasArome = false
        var hasIcon = false

        for idx in 0..<epochs.count {
            let hoursFromNow = idx - currentHourIdx
            if hoursFromNow < 0 || hoursFromNow > 24 { continue }

            let isShort = hoursFromNow < 48
            let epoch = epochs[idx]

            let aromeT = numberAt(hourlyDict, key: "temperature_2m_meteofrance_arome_france_hd", index: idx)
            let iconT = numberAt(hourlyDict, key: "temperature_2m_icon_eu", index: idx)
            let ecmwfT = numberAt(hourlyDict, key: "temperature_2m_ecmwf_ifs025", index: idx)
            let bestT = numberAt(hourlyDict, key: "temperature_2m_best_match", index: idx)

            let primarySource: String
            let temp: Double
            let wmoCode: Int
            let precipProb: Int
            let precipMm: Double

            if isShort {
                if aromeT != nil {
                    primarySource = "AROME HD"
                    hasArome = true
                } else if iconT != nil {
                    primarySource = "ICON-EU"
                    hasIcon = true
                } else {
                    primarySource = "ECMWF"
                }
                temp = firstValid(aromeT, iconT, ecmwfT, bestT) ?? 0
                wmoCode = Int(round(firstValid(
                    numberAt(hourlyDict, key: "weather_code_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "weather_code_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "weather_code_best_match", index: idx)
                ) ?? 0))
                precipProb = max(0, min(100, Int(round(firstValid(
                    numberAt(hourlyDict, key: "precipitation_probability_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "precipitation_probability_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "precipitation_probability_best_match", index: idx)
                ) ?? 0))))
                precipMm = max(0, firstValid(
                    numberAt(hourlyDict, key: "precipitation_meteofrance_arome_france_hd", index: idx),
                    numberAt(hourlyDict, key: "precipitation_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "precipitation_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "precipitation_best_match", index: idx)
                ) ?? 0)
            } else {
                primarySource = "ECMWF"
                temp = firstValid(ecmwfT, bestT, iconT) ?? 0
                wmoCode = Int(round(firstValid(
                    numberAt(hourlyDict, key: "weather_code_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "weather_code_best_match", index: idx),
                    numberAt(hourlyDict, key: "weather_code_icon_eu", index: idx)
                ) ?? 0))
                precipProb = max(0, min(100, Int(round(firstValid(
                    numberAt(hourlyDict, key: "precipitation_probability_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "precipitation_probability_best_match", index: idx),
                    numberAt(hourlyDict, key: "precipitation_probability_icon_eu", index: idx)
                ) ?? 0))))
                precipMm = max(0, firstValid(
                    numberAt(hourlyDict, key: "precipitation_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "precipitation_best_match", index: idx),
                    numberAt(hourlyDict, key: "precipitation_icon_eu", index: idx)
                ) ?? 0)
            }

            let isDayVal = (firstValid(
                numberAt(hourlyDict, key: "is_day_best_match", index: idx),
                numberAt(hourlyDict, key: "is_day_ecmwf_ifs025", index: idx)
            ) ?? 1) == 1

            if idx == currentHourIdx {
                hasFusedCurrentHourTemp = (aromeT != nil || iconT != nil || ecmwfT != nil)
                curHourTemp = temp
                curHourApparent = firstValid(
                    numberAt(hourlyDict, key: "apparent_temperature_meteofrance_arome_france_hd", index: idx),
                    numberAt(hourlyDict, key: "apparent_temperature_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "apparent_temperature_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "apparent_temperature_best_match", index: idx)
                )
                curHourHumidity = firstValid(
                    numberAt(hourlyDict, key: "relative_humidity_2m_meteofrance_arome_france_hd", index: idx),
                    numberAt(hourlyDict, key: "relative_humidity_2m_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "relative_humidity_2m_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "relative_humidity_2m_best_match", index: idx)
                ).map { max(0, min(100, Int(round($0)))) }
                curHourWind = firstValid(
                    numberAt(hourlyDict, key: "wind_speed_10m_meteofrance_arome_france_hd", index: idx),
                    numberAt(hourlyDict, key: "wind_speed_10m_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "wind_speed_10m_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "wind_speed_10m_best_match", index: idx)
                )
                curHourGusts = firstValid(
                    numberAt(hourlyDict, key: "wind_gusts_10m_meteofrance_arome_france_hd", index: idx),
                    numberAt(hourlyDict, key: "wind_gusts_10m_icon_eu", index: idx),
                    numberAt(hourlyDict, key: "wind_gusts_10m_ecmwf_ifs025", index: idx),
                    numberAt(hourlyDict, key: "wind_gusts_10m_best_match", index: idx)
                )
                curHourCode = wmoCode
                curHourIsDay = isDayVal
            }

            let label = (idx == currentHourIdx) ? "Ara" : hourFmt.string(from: Date(timeIntervalSince1970: epoch))
            hourlyPoints.append(
                TempsHourlyPoint(
                    epochSeconds: epoch,
                    hourLabel: label,
                    temperature: temp,
                    weatherCode: wmoCode,
                    isDay: isDayVal,
                    precipProbability: precipProb,
                    precipMm: precipMm,
                    primarySource: primarySource
                )
            )
        }

        let curDtoTemp = (currentDict["temperature_2m"] as? NSNumber)?.doubleValue
        var finalTemp = (hasFusedCurrentHourTemp ? curHourTemp : firstValid(curDtoTemp, curHourTemp)) ?? 0
        let finalApparent = firstValid(
            (currentDict["apparent_temperature"] as? NSNumber)?.doubleValue,
            curHourApparent,
            finalTemp
        ) ?? finalTemp
        var finalHumidity = Int(round(firstValid(
            (currentDict["relative_humidity_2m"] as? NSNumber)?.doubleValue,
            curHourHumidity.map(Double.init)
        ) ?? 50))
        var finalWind = firstValid(
            (currentDict["wind_speed_10m"] as? NSNumber)?.doubleValue,
            curHourWind
        ) ?? 0
        var finalGusts = firstValid(
            (currentDict["wind_gusts_10m"] as? NSNumber)?.doubleValue,
            curHourGusts,
            finalWind
        ) ?? finalWind
        let finalCode = Int(round(firstValid(
            (currentDict["weather_code"] as? NSNumber)?.doubleValue,
            curHourCode.map(Double.init)
        ) ?? 0))
        let finalIsDay = ((currentDict["is_day"] as? NSNumber)?.intValue ?? (curHourIsDay == false ? 0 : 1)) == 1

        // XEMA Override
        var xemaInfo: TempsXemaInfo?
        var isXemaActive = false
        if let match = xemaMatch {
            let age = nowEpoch - match.observation.observationEpochSeconds
            let isFresh = age >= -xemaMaxClockSkewSeconds && age <= xemaFreshnessMaxAgeSeconds
            let isAltOk = locationElevationMeters.map { abs(match.station.altitudeMeters - $0) <= maxXemaElevationDiffMeters } ?? true
            isXemaActive = xemaOverrideEnabled && isFresh && isAltOk

            if isXemaActive {
                if let t = match.observation.temperatureC { finalTemp = t }
                if let h = match.observation.humidityPercent { finalHumidity = h }
                if let w = match.observation.windSpeedKmh { finalWind = w }
                if let g = match.observation.windGustsKmh { finalGusts = max(finalWind, g) }
            }

            xemaInfo = TempsXemaInfo(
                stationCode: match.station.code,
                stationName: match.station.name,
                distanceKm: match.distanceKm,
                altitudeMeters: match.station.altitudeMeters,
                observationEpochSeconds: match.observation.observationEpochSeconds,
                isActiveOverride: isXemaActive,
                temperatureC: match.observation.temperatureC
            )
        }

        // Daily min/max for today
        let minToday = firstValid(
            numberAt(dailyDict, key: "temperature_2m_min_meteofrance_arome_france_hd", index: 0),
            numberAt(dailyDict, key: "temperature_2m_min_icon_eu", index: 0),
            numberAt(dailyDict, key: "temperature_2m_min_ecmwf_ifs025", index: 0),
            numberAt(dailyDict, key: "temperature_2m_min_best_match", index: 0)
        ).map { min($0, finalTemp) }

        let maxToday = firstValid(
            numberAt(dailyDict, key: "temperature_2m_max_meteofrance_arome_france_hd", index: 0),
            numberAt(dailyDict, key: "temperature_2m_max_icon_eu", index: 0),
            numberAt(dailyDict, key: "temperature_2m_max_ecmwf_ifs025", index: 0),
            numberAt(dailyDict, key: "temperature_2m_max_best_match", index: 0)
        ).map { max($0, finalTemp) }

        var summaryParts: [String] = []
        if isXemaActive { summaryParts.append("XEMA") }
        if hasArome { summaryParts.append("AROME HD") }
        else if hasIcon { summaryParts.append("ICON-EU") }
        summaryParts.append("ECMWF")

        return TempsSnapshot(
            cityName: cityName,
            fetchedAt: Date(),
            temperature: finalTemp,
            apparentTemperature: finalApparent,
            conditionWmoCode: finalCode,
            isDay: finalIsDay,
            humidityPercent: finalHumidity,
            windSpeedKmh: finalWind,
            windGustsKmh: finalGusts,
            tempMinToday: minToday,
            tempMaxToday: maxToday,
            activeModelSummary: summaryParts.joined(separator: " + "),
            xemaInfo: xemaInfo,
            hourly: Array(hourlyPoints.prefix(16)),
            timezoneID: timezoneID
        )
    }
}
