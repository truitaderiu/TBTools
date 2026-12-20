import AppKit

final class ClockWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .clock
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.clock")

    private let options: ClockOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var timer: Timer?
    private var timeLabel: NSTextField?
    private var tzLabel: NSTextField?
    private var showingSecondary = false
    private let timeFormatter = DateFormatter()

    init(options: ClockOptions, detailPresenter: TouchBarDetailPresenter?) {
        self.options = options
        self.detailPresenter = detailPresenter
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let time = TBStyle.makeLabel(
            "--:--:--",
            font: TBStyle.monoFont(size: 13.5, weight: .semibold),
            color: TBStyle.primaryText,
            alignment: .center
        )
        let tz = TBStyle.makeLabel(
            "",
            font: NSFont.systemFont(ofSize: 8.5, weight: .medium),
            color: TBStyle.secondaryText,
            alignment: .center
        )

        let stack = NSStackView(views: [time, tz])
        stack.orientation = .vertical
        stack.spacing = -1
        stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.timeLabel = time
        self.tzLabel = tz
        updateDisplay()

        item.view = pill
        return item
    }

    func start() {
        stop()
        updateDisplay()
        let interval: TimeInterval = options.showSeconds ? 1.0 : 15.0
        let now = Date()
        let nextFire: Date
        if options.showSeconds {
            let frac = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.0)
            nextFire = now.addingTimeInterval(max(0.05, 1.0 - frac))
        } else {
            nextFire = now.addingTimeInterval(interval)
        }
        let timer = Timer(fire: nextFire, interval: interval, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        timer.tolerance = options.showSeconds ? 0.05 : 1.0
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func handleTap() {
        guard let presenter = detailPresenter else {
            togglePrimarySecondary()
            return
        }
        let session = ClockDetailSession(
            options: options,
            showingSecondary: showingSecondary,
            onToggleZone: { [weak self] in
                self?.togglePrimarySecondary()
            }
        )
        presenter.presentDetail(session)
    }

    private func togglePrimarySecondary() {
        guard !options.secondaryTimeZoneID.isEmpty else { return }
        showingSecondary.toggle()
        updateDisplay()
    }

    private func activeTimeZone() -> TimeZone {
        if showingSecondary, let tz = TimeZone(identifier: options.secondaryTimeZoneID) {
            return tz
        }
        if !options.primaryTimeZoneID.isEmpty, let tz = TimeZone(identifier: options.primaryTimeZoneID) {
            return tz
        }
        return TimeZone.current
    }

    private func updateDisplay() {
        guard let timeLabel = timeLabel, let tzLabel = tzLabel else { return }
        let tz = activeTimeZone()
        let now = Date()

        timeFormatter.timeZone = tz
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        if options.use24Hour {
            timeFormatter.dateFormat = options.showSeconds ? "HH:mm:ss" : "HH:mm"
        } else {
            timeFormatter.dateFormat = options.showSeconds ? "hh:mm:ss a" : "hh:mm a"
        }

        timeLabel.stringValue = timeFormatter.string(from: now)

        let tzText = formatTimeZone(tz, at: now)
        let baseColor = showingSecondary ? TBStyle.accentAmber : TBStyle.secondaryText
        if options.showDST {
            let isDST = tz.isDaylightSavingTime(for: now)
            let attr = NSMutableAttributedString(
                string: tzText,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 8.5, weight: .medium),
                    .foregroundColor: baseColor
                ]
            )
            attr.append(NSAttributedString(
                string: " · ",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 8.0, weight: .regular),
                    .foregroundColor: NSColor(white: 0.45, alpha: 1.0)
                ]
            ))
            attr.append(NSAttributedString(
                string: isDST ? "DST on" : "DST off",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 8.0, weight: isDST ? .semibold : .medium),
                    .foregroundColor: isDST ? TBStyle.accentAmber : NSColor(white: 0.52, alpha: 1.0)
                ]
            ))
            tzLabel.attributedStringValue = attr
        } else {
            tzLabel.stringValue = tzText
            tzLabel.textColor = baseColor
        }
    }

    private func formatTimeZone(_ tz: TimeZone, at date: Date) -> String {
        let abbr = tz.abbreviation(for: date) ?? tz.identifier
        let offsetSeconds = tz.secondsFromGMT(for: date)
        let hours = offsetSeconds / 3600
        let mins = abs(offsetSeconds % 3600) / 60
        let utcStr: String
        if offsetSeconds == 0 {
            utcStr = "UTC"
        } else if mins == 0 {
            utcStr = String(format: "UTC%+d", hours)
        } else {
            utcStr = String(format: "UTC%+d:%02d", hours, mins)
        }

        switch options.timezoneStyle {
        case .abbreviation:
            return abbr
        case .utcOffset:
            return utcStr
        case .both:
            return abbr == utcStr ? utcStr : "\(abbr) · \(utcStr)"
        }
    }
}

// MARK: - World Clock Detail Sub-Bar

private final class ClockDetailSession: NSObject, TouchBarDetailSession {
    private let options: ClockOptions
    private var showingSecondary: Bool
    private let onToggleZone: () -> Void

    private let toggleID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.clock.toggle")
    private let listID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.clock.list")

    private var timer: Timer?
    private var toggleButton: TBButton?
    private var entries: [(label: String, tz: TimeZone, timeLabel: NSTextField, metaLabel: NSTextField)] = []
    private let formatter = DateFormatter()

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        if options.secondaryTimeZoneID.isEmpty {
            return [listID]
        }
        return [toggleID, listID]
    }

    init(options: ClockOptions, showingSecondary: Bool, onToggleZone: @escaping () -> Void) {
        self.options = options
        self.showingSecondary = showingSecondary
        self.onToggleZone = onToggleZone
        super.init()
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        if identifier == toggleID {
            let item = NSCustomTouchBarItem(identifier: toggleID)
            let btn = TBButton(title: toggleButtonTitle(), target: self, action: #selector(toggleTapped))
            btn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            btn.pillBackgroundColor = showingSecondary ? TBStyle.accentAmber.withAlphaComponent(0.28) : TBStyle.pillBackgroundActive
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 70),
                btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            self.toggleButton = btn
            item.view = btn
            return item
        }

        if identifier == listID {
            let item = NSCustomTouchBarItem(identifier: listID)
            let stack = NSStackView()
            stack.orientation = .horizontal
            stack.spacing = 6
            stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            stack.translatesAutoresizingMaskIntoConstraints = false

            let zones: [(String, TimeZone)] = [
                ("Local", TimeZone.current),
                ("UTC", TimeZone(identifier: "UTC") ?? TimeZone.current),
                ("Londres", TimeZone(identifier: "Europe/London") ?? TimeZone.current),
                ("Nova York", TimeZone(identifier: "America/New_York") ?? TimeZone.current),
                ("Tòquio", TimeZone(identifier: "Asia/Tokyo") ?? TimeZone.current)
            ]

            entries.removeAll()
            for (name, tz) in zones {
                let pill = TBPillContainerView()
                let tLabel = TBStyle.makeLabel("--:--:--", font: TBStyle.monoFont(size: 11.5, weight: .semibold), color: .white, alignment: .center)
                let mLabel = TBStyle.makeLabel(name, font: NSFont.systemFont(ofSize: 8.0, weight: .medium), color: TBStyle.secondaryText, alignment: .center)
                let vStack = NSStackView(views: [tLabel, mLabel])
                vStack.orientation = .vertical
                vStack.spacing = -1
                vStack.alignment = .centerX
                vStack.translatesAutoresizingMaskIntoConstraints = false
                pill.addSubview(vStack)
                NSLayoutConstraint.activate([
                    vStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
                    vStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
                    vStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                    pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
                ])
                stack.addArrangedSubview(pill)
                entries.append((name, tz, tLabel, mLabel))
            }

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

            updateTimes()
            item.view = scroll
            return item
        }

        return nil
    }

    func start() {
        stop()
        updateTimes()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateTimes()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func toggleTapped() {
        showingSecondary.toggle()
        onToggleZone()
        toggleButton?.title = toggleButtonTitle()
        toggleButton?.pillBackgroundColor = showingSecondary ? TBStyle.accentAmber.withAlphaComponent(0.28) : TBStyle.pillBackgroundActive
    }

    private func toggleButtonTitle() -> String {
        let target = showingSecondary ? "Secundària" : "Principal"
        return "⇄ \(target)"
    }

    private func updateTimes() {
        let now = Date()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = options.use24Hour ? "HH:mm:ss" : "hh:mm:ss a"
        for entry in entries {
            formatter.timeZone = entry.tz
            entry.timeLabel.stringValue = formatter.string(from: now)
            let isDST = entry.tz.isDaylightSavingTime(for: now)
            let attr = NSMutableAttributedString(
                string: entry.label,
                attributes: [.font: NSFont.systemFont(ofSize: 8.0, weight: .medium), .foregroundColor: TBStyle.secondaryText]
            )
            attr.append(NSAttributedString(
                string: isDST ? " · DST on" : " · DST off",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 7.5, weight: isDST ? .semibold : .regular),
                    .foregroundColor: isDST ? TBStyle.accentAmber : NSColor(white: 0.50, alpha: 1.0)
                ]
            ))
            entry.metaLabel.attributedStringValue = attr
        }
    }
}
