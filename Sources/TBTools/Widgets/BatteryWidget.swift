import AppKit
import IOKit
import IOKit.ps

fileprivate struct SmartBatteryDetails {
    var percentage: Int = 0
    var isCharging: Bool = false
    var isPluggedIn: Bool = false
    var watts: Double? = nil
    var adapterWatts: Int? = nil
    var timeRemainingMinutes: Int? = nil
    var cycleCount: Int? = nil
    var healthPercent: Int? = nil
}

fileprivate func readSmartBatteryDetails() -> SmartBatteryDetails? {
    var details = SmartBatteryDetails()
    var foundAny = false

    if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
       let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
                  let capacity = desc[kIOPSCurrentCapacityKey as String] as? Int,
                  let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                  maxCap > 0 else { continue }
            details.percentage = max(0, min(100, Int(round((Double(capacity) / Double(maxCap)) * 100.0))))
            details.isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            details.isPluggedIn = (desc[kIOPSPowerSourceStateKey as String] as? String) == (kIOPSACPowerValue as String)
            foundAny = true
            break
        }
    }

    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    if service != 0 {
        defer { IOObjectRelease(service) }
        var propsRef: Unmanaged<CFMutableDictionary>?
        if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
           let dict = propsRef?.takeRetainedValue() as? [String: Any] {
            foundAny = true

            if let isCharging = dict["IsCharging"] as? Bool {
                details.isCharging = isCharging
            }
            if let external = dict["ExternalConnected"] as? Bool {
                details.isPluggedIn = external
            }
            if let cycles = dict["CycleCount"] as? Int {
                details.cycleCount = cycles
            }
            if let timeRem = dict["TimeRemaining"] as? Int, timeRem > 0, timeRem < 65535 {
                details.timeRemainingMinutes = timeRem
            }
            if let adapter = dict["AdapterDetails"] as? [String: Any],
               let watts = adapter["Watts"] as? Int, watts > 0 {
                details.adapterWatts = watts
            }

            let voltageMV = (dict["Voltage"] as? NSNumber)?.doubleValue
            let rawAmp = (dict["InstantAmperage"] as? NSNumber) ?? (dict["Amperage"] as? NSNumber)
            if let v = voltageMV, let ampNum = rawAmp {
                let signedAmpsMA = Double(Int64(bitPattern: ampNum.uint64Value))
                details.watts = (v * signedAmpsMA) / 1_000_000.0
            }

            if let batData = dict["BatteryData"] as? [String: Any] {
                if details.watts == nil, let pwrNum = batData["BatteryPower"] as? NSNumber {
                    let signedMW = Double(Int64(bitPattern: pwrNum.uint64Value))
                    details.watts = signedMW / 1000.0
                }
                if let fcc = (batData["FullChargeCapacity"] as? NSNumber)?.doubleValue,
                   let dc = (batData["DesignCapacity"] as? NSNumber)?.doubleValue,
                   dc > 0 {
                    details.healthPercent = max(0, min(100, Int(round((fcc / dc) * 100.0))))
                }
            }
        }
    }

    return foundAny ? details : nil
}

final class BatteryWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .battery
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.battery")

    private let options: BatteryOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var iconView: NSImageView?
    private var percentLabel: NSTextField?

    init(options: BatteryOptions, detailPresenter: TouchBarDetailPresenter?) {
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

        let percent = TBStyle.makeLabel(
            "--%",
            font: TBStyle.monoFont(size: 12, weight: .medium),
            color: TBStyle.primaryText,
            alignment: .left
        )
        percent.isHidden = !options.showPercentage

        let stack = NSStackView(views: options.showPercentage ? [icon, percent] : [icon])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.iconView = icon
        self.percentLabel = percent
        updateDisplay()

        item.view = pill
        return item
    }

    func start() {
        stop()
        updateDisplay()
        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateDisplay()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
    }

    @objc private func handleTap() {
        detailPresenter?.presentDetail(BatteryDetailSession())
    }

    private func updateDisplay() {
        guard let iconView = iconView, let percentLabel = percentLabel else { return }
        guard let info = readSmartBatteryDetails() else {
            iconView.image = TBStyle.symbolImage("powerplug.fill", pointSize: 13, color: TBStyle.primaryText)
            percentLabel.stringValue = "AC"
            return
        }

        let symbolName: String
        let color: NSColor

        if info.isCharging {
            symbolName = "battery.100.bolt"
            color = TBStyle.accentGreen
        } else {
            switch info.percentage {
            case 80...100: symbolName = "battery.100"
            case 55..<80: symbolName = "battery.75"
            case 30..<55: symbolName = "battery.50"
            case 12..<30: symbolName = "battery.25"
            default: symbolName = "battery.0"
            }
            if info.percentage <= 10 {
                color = TBStyle.accentRed
            } else if info.percentage <= 20 {
                color = TBStyle.accentOrange
            } else if info.isPluggedIn {
                color = TBStyle.accentGreen
            } else {
                color = TBStyle.primaryText
            }
        }

        iconView.image = TBStyle.symbolImage(symbolName, pointSize: 14, weight: .regular, color: color)
        percentLabel.stringValue = "\(info.percentage)%"
        percentLabel.textColor = info.percentage <= 10 && !info.isCharging ? TBStyle.accentRed : TBStyle.primaryText
    }
}

// MARK: - Battery Watts Detail Sub-Bar

private final class BatteryDetailSession: NSObject, TouchBarDetailSession {
    private let powerID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.bat.power")
    private let timeID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.bat.time")
    private let healthID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.bat.health")

    private var timer: Timer?
    private var smcReader: SMCReader?
    private var cachedSmartDetails: SmartBatteryDetails?
    private var tickCount: Int = 0

    private var powerIcon: NSImageView?
    private var powerLabel: NSTextField?
    private var adapterLabel: NSTextField?
    private var timeLabel: NSTextField?
    private var healthLabel: NSTextField?

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        [powerID, timeID, healthID]
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case powerID:
            let item = NSCustomTouchBarItem(identifier: powerID)
            let pill = TBPillContainerView()
            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
            let watts = TBStyle.makeLabel("-- W", font: TBStyle.monoFont(size: 12.5, weight: .semibold), color: .white)
            let adapter = TBStyle.makeLabel("", font: NSFont.systemFont(ofSize: 9.5, weight: .medium), color: TBStyle.secondaryText)
            let stack = NSStackView(views: [icon, watts, adapter])
            stack.orientation = .horizontal
            stack.spacing = 5
            stack.alignment = .centerY
            stack.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.powerIcon = icon
            self.powerLabel = watts
            self.adapterLabel = adapter
            item.view = pill
            return item

        case timeID:
            let item = NSCustomTouchBarItem(identifier: timeID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("Temps: --", font: TBStyle.monoFont(size: 11, weight: .medium), color: .white)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.timeLabel = lbl
            item.view = pill
            return item

        case healthID:
            let item = NSCustomTouchBarItem(identifier: healthID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("Salut: --%", font: TBStyle.monoFont(size: 11, weight: .medium), color: TBStyle.secondaryText)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.healthLabel = lbl
            item.view = pill
            return item

        default:
            return nil
        }
    }

    func start() {
        stop()
        smcReader = SMCReader()
        cachedSmartDetails = readSmartBatteryDetails()
        tickCount = 0
        update()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.update()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        smcReader = nil
    }

    private func update() {
        if tickCount == 0 || tickCount % 12 == 0 {
            cachedSmartDetails = readSmartBatteryDetails()
        }
        tickCount += 1

        let smc = smcReader?.readPowerSnapshot()
        let info = cachedSmartDetails

        let netW = smc?.netBatteryWatts ?? info?.watts
        if let w = netW {
            if w > 0.05 {
                powerIcon?.image = TBStyle.symbolImage("bolt.fill", pointSize: 12, color: TBStyle.accentGreen)
                powerLabel?.stringValue = String(format: "+%.1f W", w)
                powerLabel?.textColor = TBStyle.accentGreen
            } else if w < -0.05 {
                powerIcon?.image = TBStyle.symbolImage("arrow.down.right", pointSize: 12, color: TBStyle.accentAmber)
                powerLabel?.stringValue = String(format: "%.1f W", w)
                powerLabel?.textColor = TBStyle.accentAmber
            } else {
                powerIcon?.image = TBStyle.symbolImage("equal", pointSize: 11, color: TBStyle.secondaryText)
                powerLabel?.stringValue = "0.0 W"
                powerLabel?.textColor = TBStyle.primaryText
            }
        } else {
            powerLabel?.stringValue = "-- W"
        }

        if let dcIn = smc?.dcInWatts, dcIn > 0.5, let sysW = smc?.systemWatts {
            adapterLabel?.stringValue = ""
            adapterLabel?.isHidden = true
            timeLabel?.stringValue = String(format: "Cons %.1fW · AC %.1fW", sysW, dcIn)
            timeLabel?.textColor = .white
        } else if let sysW = smc?.systemWatts, sysW > 0.1 {
            adapterLabel?.stringValue = ""
            adapterLabel?.isHidden = true
            if let mins = info?.timeRemainingMinutes {
                let h = mins / 60
                let m = mins % 60
                timeLabel?.stringValue = h > 0 ? "Restant \(h)h \(m)m" : "Restant \(m)m"
            } else {
                timeLabel?.stringValue = String(format: "Sistema %.1fW", sysW)
            }
            timeLabel?.textColor = .white
        } else {
            if info?.isPluggedIn == true, let aw = info?.adapterWatts {
                adapterLabel?.stringValue = "(\(aw)W AC)"
                adapterLabel?.isHidden = false
            } else {
                adapterLabel?.isHidden = true
            }
            if let mins = info?.timeRemainingMinutes {
                let h = mins / 60
                let m = mins % 60
                let verb = (info?.isCharging == true) ? "Càrrega" : "Restant"
                timeLabel?.stringValue = h > 0 ? "\(verb) \(h)h \(m)m" : "\(verb) \(m)m"
            } else if info?.isPluggedIn == true && info?.isCharging == false && (info?.percentage ?? 0) >= 99 {
                timeLabel?.stringValue = "Carregada"
            } else {
                timeLabel?.stringValue = "Calculant…"
            }
        }

        if let dcIn = smc?.dcInWatts, dcIn > 0.5,
           let mins = info?.timeRemainingMinutes, info?.isCharging == true {
            let h = mins / 60
            let m = mins % 60
            let timePart = h > 0 ? "\(h)h \(m)m" : "\(m)m"
            if let hp = info?.healthPercent {
                healthLabel?.stringValue = "Càrrega \(timePart) · \(hp)%"
            } else {
                healthLabel?.stringValue = "Càrrega \(timePart)"
            }
        } else {
            var parts: [String] = []
            if let h = info?.healthPercent { parts.append("Salut \(h)%") }
            if let c = info?.cycleCount { parts.append("\(c) cicles") }
            healthLabel?.stringValue = parts.isEmpty ? "Info n/d" : parts.joined(separator: " · ")
        }
    }
}
