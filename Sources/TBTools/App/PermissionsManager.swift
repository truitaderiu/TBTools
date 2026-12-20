import AppKit
import ApplicationServices
import CoreLocation

extension Notification.Name {
    static let tbToolsPermissionsDidChange = Notification.Name("TBToolsPermissionsDidChange")
    static let tbToolsLocationDidUpdate = Notification.Name("TBToolsLocationDidUpdate")
}

final class PermissionsManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var locationAuthorized: Bool = false
    @Published var accessibilityAuthorized: Bool = false
    @Published var currentLocation: CLLocation? = nil
    @Published var currentPlaceName: String? = nil

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocodedLocation: CLLocation?
    private var activeObserver: NSObjectProtocol?
    private var accessibilityObserver: NSObjectProtocol?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        refresh()

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }

        accessibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refresh()
            }
        }
    }

    deinit {
        if let obs = activeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = accessibilityObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
    }

    func refresh() {
        let status = locationManager.authorizationStatus
        let locOK = (status == .authorizedAlways || status == .authorized)
        let axOK = AXIsProcessTrusted()

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.locationAuthorized = locOK
            self.accessibilityAuthorized = axOK
            if locOK && self.currentLocation == nil {
                self.locationManager.requestLocation()
            }
            NotificationCenter.default.post(name: .tbToolsPermissionsDidChange, object: nil)
        }
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refresh()
        }
    }

    func requestLocation() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.locationManager.stopUpdatingLocation()
            self?.refresh()
        }
    }

    func requestSingleLocationUpdate() {
        guard locationAuthorized else { return }
        locationManager.requestLocation()
    }

    func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        refresh()
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorized {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentLocation = latest
            self.resolvePlaceNameIfNeeded(for: latest)
            NotificationCenter.default.post(name: .tbToolsLocationDidUpdate, object: latest)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("TBTools: error obtenint ubicació: \(error.localizedDescription)")
    }

    private func resolvePlaceNameIfNeeded(for location: CLLocation) {
        if let prev = lastGeocodedLocation, prev.distance(from: location) < 1500, currentPlaceName != nil {
            return
        }
        lastGeocodedLocation = location

        geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "ca_ES")) { [weak self] placemarks, error in
            guard let self = self else { return }
            if let pm = placemarks?.first,
               let name = pm.locality ?? pm.subAdministrativeArea ?? pm.name,
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DispatchQueue.main.async {
                    self.currentPlaceName = name
                    NotificationCenter.default.post(name: .tbToolsLocationDidUpdate, object: location)
                }
                return
            }

            // Fallback to OpenStreetMap Nominatim (same strategy as Temps)
            self.reverseGeocodeNominatim(location)
        }
    }

    private func reverseGeocodeNominatim(_ location: CLLocation) {
        let lat = String(format: "%.5f", location.coordinate.latitude)
        let lon = String(format: "%.5f", location.coordinate.longitude)
        guard let url = URL(string: "https://nominatim.openstreetmap.org/reverse?lat=\(lat)&lon=\(lon)&format=json&accept-language=ca") else {
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("TempsTBTools/1.2 (macOS)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self = self,
                  let data = data,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let address = json["address"] as? [String: Any] else { return }

            let keys = ["city", "town", "village", "municipality", "hamlet", "suburb"]
            var resolved: String?
            for key in keys {
                if let val = address[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    resolved = val
                    break
                }
            }
            guard let finalName = resolved else { return }
            DispatchQueue.main.async {
                self.currentPlaceName = finalName
                NotificationCenter.default.post(name: .tbToolsLocationDidUpdate, object: location)
            }
        }.resume()
    }
}
