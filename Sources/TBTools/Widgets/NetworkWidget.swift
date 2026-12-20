import AppKit
import CoreWLAN
import Darwin
import Network

fileprivate func readNetworkBytes() -> (rx: UInt64, tx: UInt64)? {
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
    defer { freeifaddrs(first) }

    var rx: UInt64 = 0
    var tx: UInt64 = 0
    var cursor: UnsafeMutablePointer<ifaddrs>? = first

    while let ptr = cursor {
        let ifa = ptr.pointee
        let name = String(cString: ifa.ifa_name)
        if name.hasPrefix("en"),
           let addr = ifa.ifa_addr,
           addr.pointee.sa_family == UInt8(AF_LINK),
           let dataPtr = ifa.ifa_data {
            let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            rx &+= UInt64(data.ifi_ibytes)
            tx &+= UInt64(data.ifi_obytes)
        }
        cursor = ifa.ifa_next
    }
    return (rx, tx)
}

fileprivate func readLocalIPv4() -> String? {
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
    defer { freeifaddrs(first) }

    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let ptr = cursor {
        let ifa = ptr.pointee
        let name = String(cString: ifa.ifa_name)
        if name.hasPrefix("en"), let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if !ip.hasPrefix("127.") {
                    return ip
                }
            }
        }
        cursor = ifa.ifa_next
    }
    return nil
}

fileprivate func formatNetworkRate(_ bytesPerSec: Double) -> String {
    if bytesPerSec >= 1_048_576 {
        return String(format: "%.1fM", bytesPerSec / 1_048_576)
    } else if bytesPerSec >= 1024 {
        return String(format: "%.0fK", bytesPerSec / 1024)
    } else {
        return String(format: "%.0fB", bytesPerSec)
    }
}

final class NetworkWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .network
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.network")

    private let options: NetworkOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var monitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.sage.tbtools.network")
    private var permObserver: NSObjectProtocol?
    private var iconView: NSImageView?

    private var isConnected = false
    private var connectionType: NWInterface.InterfaceType?

    init(options: NetworkOptions, detailPresenter: TouchBarDetailPresenter?) {
        self.options = options
        self.detailPresenter = detailPresenter
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown

        pill.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            pill.widthAnchor.constraint(equalToConstant: 32),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.iconView = icon
        updateIcon()

        item.view = pill
        return item
    }

    func start() {
        stop()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isConnected = (path.status == .satisfied)
                if path.usesInterfaceType(.wifi) {
                    self.connectionType = .wifi
                } else if path.usesInterfaceType(.wiredEthernet) {
                    self.connectionType = .wiredEthernet
                } else {
                    self.connectionType = nil
                }
                self.updateIcon()
            }
        }
        monitor.start(queue: monitorQueue)
        self.monitor = monitor

        permObserver = NotificationCenter.default.addObserver(
            forName: .tbToolsPermissionsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateIcon()
        }
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        if let obs = permObserver {
            NotificationCenter.default.removeObserver(obs)
            permObserver = nil
        }
    }

    @objc private func handleTap() {
        guard let presenter = detailPresenter else { return }
        let session = NetworkDetailSession(
            isConnected: isConnected,
            connectionType: connectionType,
            presenter: presenter
        )
        presenter.presentDetail(session)
    }

    private func updateIcon() {
        guard let iconView = iconView else { return }
        guard isConnected else {
            iconView.image = TBStyle.symbolImage("wifi.slash", pointSize: 13, color: TBStyle.accentRed)
            return
        }
        let symbolName = connectionType == .wiredEthernet ? "cable.connector" : "wifi"
        iconView.image = TBStyle.symbolImage(symbolName, pointSize: 13, color: TBStyle.primaryText)
    }
}

// MARK: - Network Detail Sub-Bar

private final class NetworkDetailSession: NSObject, TouchBarDetailSession {
    private let isConnected: Bool
    private let connectionType: NWInterface.InterfaceType?
    private weak var presenter: TouchBarDetailPresenter?

    private let ssidID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.net.ssid")
    private let ipID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.net.ip")
    private let speedID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.net.speed")
    private let rssiID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.net.rssi")

    private var timer: Timer?
    private var lastBytes: (rx: UInt64, tx: UInt64, time: TimeInterval)?
    private var speedLabel: NSTextField?
    private var rssiLabel: NSTextField?

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        guard isConnected else { return [ssidID] }
        if connectionType == .wifi {
            return [ssidID, ipID, speedID, rssiID]
        }
        return [ssidID, ipID, speedID]
    }

    init(isConnected: Bool, connectionType: NWInterface.InterfaceType?, presenter: TouchBarDetailPresenter) {
        self.isConnected = isConnected
        self.connectionType = connectionType
        self.presenter = presenter
        super.init()
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case ssidID:
            let item = NSCustomTouchBarItem(identifier: ssidID)
            if !isConnected {
                let pill = TBPillContainerView()
                let lbl = TBStyle.makeLabel("Sense connexió", font: NSFont.systemFont(ofSize: 11, weight: .medium), color: TBStyle.accentRed)
                pill.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                    lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                    lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                    pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
                ])
                item.view = pill
                return item
            }

            if connectionType == .wifi, let ssid = CWWiFiClient.shared().interface()?.ssid(), !ssid.isEmpty {
                let pill = TBPillContainerView()
                let lbl = TBStyle.makeLabel(ssid, font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: .white)
                pill.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                    lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                    lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                    pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
                ])
                item.view = pill
                return item
            } else if connectionType == .wifi {
                let btn = TBButton(
                    title: "Autoritza Ubicació (SSID)",
                    image: TBStyle.symbolImage("location.slash", pointSize: 11, color: TBStyle.accentAmber),
                    target: self,
                    action: #selector(openPermissionsTapped)
                )
                btn.imagePosition = .imageLeading
                btn.font = NSFont.systemFont(ofSize: 10, weight: .medium)
                btn.pillBackgroundColor = TBStyle.accentAmber.withAlphaComponent(0.22)
                NSLayoutConstraint.activate([
                    btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
                    btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 145)
                ])
                item.view = btn
                return item
            } else {
                let pill = TBPillContainerView()
                let lbl = TBStyle.makeLabel("Ethernet", font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: .white)
                pill.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                    lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                    lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                    pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
                ])
                item.view = pill
                return item
            }

        case ipID:
            let item = NSCustomTouchBarItem(identifier: ipID)
            let pill = TBPillContainerView()
            let ip = readLocalIPv4() ?? "IP n/d"
            let lbl = TBStyle.makeLabel(ip, font: TBStyle.monoFont(size: 10.5, weight: .medium), color: TBStyle.secondaryText)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            item.view = pill
            return item

        case speedID:
            let item = NSCustomTouchBarItem(identifier: speedID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("↓0B  ↑0B", font: TBStyle.monoFont(size: 10.5, weight: .medium), color: .white)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.speedLabel = lbl
            item.view = pill
            return item

        case rssiID:
            let item = NSCustomTouchBarItem(identifier: rssiID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("-- dBm", font: TBStyle.monoFont(size: 10.5, weight: .medium), color: TBStyle.secondaryText)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.rssiLabel = lbl
            item.view = pill
            return item

        default:
            return nil
        }
    }

    func start() {
        stop()
        lastBytes = readNetworkBytes().map { ($0.rx, $0.tx, ProcessInfo.processInfo.systemUptime) }
        update()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.update()
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func update() {
        let now = ProcessInfo.processInfo.systemUptime
        if let current = readNetworkBytes() {
            if let prev = lastBytes, now > prev.time {
                let dt = now - prev.time
                let rxRate = current.rx >= prev.rx ? Double(current.rx - prev.rx) / dt : 0
                let txRate = current.tx >= prev.tx ? Double(current.tx - prev.tx) / dt : 0
                speedLabel?.stringValue = "↓\(formatNetworkRate(rxRate))  ↑\(formatNetworkRate(txRate))"
            }
            lastBytes = (current.rx, current.tx, now)
        }

        if let rssi = CWWiFiClient.shared().interface()?.rssiValue(), rssi != 0 {
            rssiLabel?.stringValue = "\(rssi) dBm"
            rssiLabel?.textColor = rssi >= -65 ? TBStyle.accentGreen : (rssi >= -78 ? TBStyle.accentAmber : TBStyle.accentRed)
        }
    }

    @objc private func openPermissionsTapped() {
        presenter?.dismissDetail()
        presenter?.openPreferencesPermissions()
    }
}
