import AppKit
import Darwin

fileprivate func readHostCPUTicks() -> host_cpu_load_info_data_t? {
    var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    var info = host_cpu_load_info_data_t()
    let result = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
            host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &size)
        }
    }
    return result == KERN_SUCCESS ? info : nil
}

fileprivate func readHostMemoryBytes() -> (usedGB: Double, totalGB: Double, percent: Double)? {
    var stats = vm_statistics64()
    var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let result = withUnsafeMutablePointer(to: &stats) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
            host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &size)
        }
    }
    guard result == KERN_SUCCESS else { return nil }

    var pageSize: vm_size_t = 0
    host_page_size(mach_host_self(), &pageSize)
    let usedPages = UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
    let usedBytes = Double(usedPages) * Double(pageSize)
    let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
    guard totalBytes > 0 else { return nil }
    let gib = 1_073_741_824.0
    return (usedBytes / gib, totalBytes / gib, min(100.0, (usedBytes / totalBytes) * 100.0))
}

final class SystemStatsWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .systemStats
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.systemStats")

    private let options: SystemStatsOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var timer: Timer?
    private var cpuLabel: NSTextField?
    private var ramLabel: NSTextField?
    private var previousCPUTicks: host_cpu_load_info_data_t?

    init(options: SystemStatsOptions, detailPresenter: TouchBarDetailPresenter?) {
        self.options = options
        self.detailPresenter = detailPresenter
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let cpu = TBStyle.makeLabel(
            "CPU --%",
            font: TBStyle.monoFont(size: 9.5, weight: .medium),
            color: TBStyle.primaryText,
            alignment: .left
        )
        let ram = TBStyle.makeLabel(
            "RAM --%",
            font: TBStyle.monoFont(size: 9.5, weight: .medium),
            color: TBStyle.secondaryText,
            alignment: .left
        )

        var views: [NSView] = []
        if options.showCPU { views.append(cpu) }
        if options.showRAM { views.append(ram) }
        if views.isEmpty { views.append(cpu) }

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.cpuLabel = cpu
        self.ramLabel = ram
        updateDisplay()

        item.view = pill
        return item
    }

    func start() {
        stop()
        previousCPUTicks = readHostCPUTicks()
        updateDisplay()
        let interval = max(1.0, min(10.0, options.refreshInterval))
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previousCPUTicks = nil
    }

    @objc private func handleTap() {
        detailPresenter?.presentDetail(SystemStatsDetailSession())
    }

    private func computeCPUUsage() -> Double? {
        guard let current = readHostCPUTicks() else { return nil }
        defer { previousCPUTicks = current }
        guard let prev = previousCPUTicks else { return nil }

        let user = Double(current.cpu_ticks.0 &- prev.cpu_ticks.0)
        let system = Double(current.cpu_ticks.1 &- prev.cpu_ticks.1)
        let idle = Double(current.cpu_ticks.2 &- prev.cpu_ticks.2)
        let nice = Double(current.cpu_ticks.3 &- prev.cpu_ticks.3)
        let total = user + system + idle + nice
        guard total > 0 else { return nil }
        return ((user + system + nice) / total) * 100.0
    }

    private func updateDisplay() {
        if let cpuLabel = cpuLabel, options.showCPU {
            if let cpu = computeCPUUsage() {
                cpuLabel.stringValue = String(format: "CPU %2.0f%%", cpu)
                cpuLabel.textColor = cpu >= 80 ? TBStyle.accentOrange : TBStyle.primaryText
            } else {
                cpuLabel.stringValue = "CPU --%"
            }
        }

        if let ramLabel = ramLabel, options.showRAM {
            if let mem = readHostMemoryBytes() {
                ramLabel.stringValue = String(format: "RAM %2.0f%%", mem.percent)
                ramLabel.textColor = mem.percent >= 85 ? TBStyle.accentOrange : TBStyle.secondaryText
            } else {
                ramLabel.stringValue = "RAM --%"
            }
        }
    }
}

// MARK: - System Stats Detail Sub-Bar

private final class SystemStatsDetailSession: NSObject, TouchBarDetailSession {
    private let cpuID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.sys.cpu")
    private let ramID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.sys.ram")
    private let thermalID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.sys.thermal")
    private let activityID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.sys.activity")

    private var timer: Timer?
    private var prevTicks: host_cpu_load_info_data_t?
    private var cpuLabel: NSTextField?
    private var ramLabel: NSTextField?
    private var thermalLabel: NSTextField?

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        [cpuID, ramID, thermalID, activityID]
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case cpuID:
            let item = NSCustomTouchBarItem(identifier: cpuID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("CPU: --%", font: TBStyle.monoFont(size: 10.5, weight: .medium), color: .white)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.cpuLabel = lbl
            item.view = pill
            return item

        case ramID:
            let item = NSCustomTouchBarItem(identifier: ramID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("RAM: -- GB", font: TBStyle.monoFont(size: 10.5, weight: .medium), color: .white)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.ramLabel = lbl
            item.view = pill
            return item

        case thermalID:
            let item = NSCustomTouchBarItem(identifier: thermalID)
            let pill = TBPillContainerView()
            let lbl = TBStyle.makeLabel("Tèrmic: Normal", font: NSFont.systemFont(ofSize: 10.5, weight: .medium), color: TBStyle.accentGreen)
            pill.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
                lbl.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.thermalLabel = lbl
            item.view = pill
            return item

        case activityID:
            let item = NSCustomTouchBarItem(identifier: activityID)
            let btn = TBButton(
                title: "Monitor",
                image: TBStyle.symbolImage("waveform.path.ecg", pointSize: 11, color: .white),
                target: self,
                action: #selector(openActivityMonitor)
            )
            btn.imagePosition = .imageLeading
            btn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            NSLayoutConstraint.activate([
                btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
                btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 78)
            ])
            item.view = btn
            return item

        default:
            return nil
        }
    }

    func start() {
        stop()
        prevTicks = readHostCPUTicks()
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
        if let cur = readHostCPUTicks() {
            if let prev = prevTicks {
                let u = Double(cur.cpu_ticks.0 &- prev.cpu_ticks.0)
                let s = Double(cur.cpu_ticks.1 &- prev.cpu_ticks.1)
                let i = Double(cur.cpu_ticks.2 &- prev.cpu_ticks.2)
                let n = Double(cur.cpu_ticks.3 &- prev.cpu_ticks.3)
                let total = u + s + i + n
                if total > 0 {
                    let userPct = ((u + n) / total) * 100.0
                    let sysPct = (s / total) * 100.0
                    cpuLabel?.stringValue = String(format: "Usr %.0f%% · Sys %.0f%%", userPct, sysPct)
                }
            }
            prevTicks = cur
        }

        if let mem = readHostMemoryBytes() {
            ramLabel?.stringValue = String(format: "RAM %.1f / %.0f GB", mem.usedGB, mem.totalGB)
        }

        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            thermalLabel?.stringValue = "Tèrmic: Normal"
            thermalLabel?.textColor = TBStyle.accentGreen
        case .fair:
            thermalLabel?.stringValue = "Tèrmic: Moderat"
            thermalLabel?.textColor = TBStyle.accentAmber
        case .serious:
            thermalLabel?.stringValue = "Tèrmic: Calent"
            thermalLabel?.textColor = TBStyle.accentOrange
        case .critical:
            thermalLabel?.stringValue = "Tèrmic: Crític"
            thermalLabel?.textColor = TBStyle.accentRed
        @unknown default:
            thermalLabel?.stringValue = "Tèrmic: --"
        }
    }

    @objc private func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.open(url)
    }
}
