import AppKit

final class DateWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .date
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.date")

    private let options: DateOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var label: NSTextField?
    private let formatter = DateFormatter()

    init(options: DateOptions, detailPresenter: TouchBarDetailPresenter?) {
        self.options = options
        self.detailPresenter = detailPresenter
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let label = TBStyle.makeLabel(
            "",
            font: NSFont.systemFont(ofSize: 12, weight: .medium),
            color: TBStyle.primaryText,
            alignment: .center
        )
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        self.label = label
        updateDisplay()
        item.view = pill
        return item
    }

    func start() {
        stop()
        updateDisplay()
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.updateDisplay()
        }
        timer.tolerance = 5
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
        detailPresenter?.presentDetail(CalendarDetailSession())
    }

    private func updateDisplay() {
        guard let label = label else { return }
        formatter.locale = Locale(identifier: "ca_ES")
        switch options.format {
        case .catalanShort:
            formatter.dateFormat = "EEE d MMM"
            let raw = formatter.string(from: Date()).replacingOccurrences(of: ".", with: "")
            label.stringValue = raw.capitalized(with: formatter.locale)
        case .numericShort:
            formatter.dateFormat = "dd/MM"
            label.stringValue = formatter.string(from: Date())
        case .weekdayDay:
            formatter.dateFormat = "EEE d"
            let raw = formatter.string(from: Date()).replacingOccurrences(of: ".", with: "")
            label.stringValue = raw.capitalized(with: formatter.locale)
        }
    }
}

// MARK: - Scrollable Calendar Detail Sub-Bar

private final class CalendarDetailSession: NSObject, TouchBarDetailSession {
    private let todayBtnID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.cal.today")
    private let stripID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.cal.strip")

    private var scrollView: NSScrollView?
    private var todayView: NSView?
    private var dayViews: [Int: (view: TBPillContainerView, isToday: Bool)] = [:]
    private var selectedOffset: Int = 0

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        [todayBtnID, stripID]
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        if identifier == todayBtnID {
            let item = NSCustomTouchBarItem(identifier: todayBtnID)
            let btn = TBButton(title: "Avui", target: self, action: #selector(scrollToTodayTapped))
            btn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            btn.pillBackgroundColor = TBStyle.appleCalendarRed.withAlphaComponent(0.38)
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 44),
                btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ])
            item.view = btn
            return item
        }

        if identifier == stripID {
            let item = NSCustomTouchBarItem(identifier: stripID)
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let locale = Locale(identifier: "ca_ES")

            let weekdayFmt = DateFormatter()
            weekdayFmt.locale = locale
            weekdayFmt.dateFormat = "EEE"

            let monthFmt = DateFormatter()
            monthFmt.locale = locale
            monthFmt.dateFormat = "MMM"

            let stack = NSStackView()
            stack.orientation = .horizontal
            stack.spacing = 4
            stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
            stack.translatesAutoresizingMaskIntoConstraints = false

            dayViews.removeAll()

            for offset in -30...30 {
                guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                let dayNum = calendar.component(.day, from: date)

                if offset == -30 || dayNum == 1 {
                    let mStr = monthFmt.string(from: date).replacingOccurrences(of: ".", with: "").uppercased()
                    let mLbl = TBStyle.makeLabel(mStr, font: NSFont.systemFont(ofSize: 9.0, weight: .bold), color: TBStyle.appleCalendarRed, alignment: .center)
                    mLbl.widthAnchor.constraint(greaterThanOrEqualToConstant: 28).isActive = true
                    stack.addArrangedSubview(mLbl)
                }

                let isToday = (offset == 0)
                let bg = isToday ? TBStyle.appleCalendarRed : TBStyle.pillBackground
                let pill = TBPillContainerView(backgroundColor: bg)
                pill.layer?.cornerRadius = 5

                let wdRaw = weekdayFmt.string(from: date).replacingOccurrences(of: ".", with: "")
                let wdText = String(wdRaw.prefix(2)).capitalized(with: locale)
                let isWeekend = calendar.isDateInWeekend(date)

                let wdLbl = TBStyle.makeLabel(
                    wdText,
                    font: NSFont.systemFont(ofSize: 7.5, weight: .medium),
                    color: isToday ? .white : (isWeekend ? TBStyle.accentOrange : TBStyle.secondaryText),
                    alignment: .center
                )
                let numLbl = TBStyle.makeLabel(
                    "\(dayNum)",
                    font: TBStyle.monoFont(size: 11.5, weight: isToday ? .bold : .semibold),
                    color: .white,
                    alignment: .center
                )

                let vStack = NSStackView(views: [wdLbl, numLbl])
                vStack.orientation = .vertical
                vStack.spacing = -1
                vStack.alignment = .centerX
                vStack.translatesAutoresizingMaskIntoConstraints = false

                pill.addSubview(vStack)
                NSLayoutConstraint.activate([
                    pill.widthAnchor.constraint(equalToConstant: 32),
                    pill.heightAnchor.constraint(equalToConstant: 28),
                    vStack.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
                    vStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor)
                ])

                let click = NSClickGestureRecognizer(target: self, action: #selector(dayTapped(_:)))
                pill.addGestureRecognizer(click)
                pill.identifier = NSUserInterfaceItemIdentifier("\(offset)")

                dayViews[offset] = (pill, isToday)
                if isToday { self.todayView = pill }
                stack.addArrangedSubview(pill)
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
            scroll.horizontalScrollElasticity = .automatic
            scroll.verticalScrollElasticity = .none
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.setContentHuggingPriority(.defaultLow, for: .horizontal)
            scroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            scroll.heightAnchor.constraint(equalToConstant: TBStyle.barHeight).isActive = true

            self.scrollView = scroll
            item.view = scroll
            return item
        }

        return nil
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.centerToday(animated: false)
        }
    }

    func stop() {}

    @objc private func scrollToTodayTapped() {
        updateSelection(0)
        centerToday(animated: true)
    }

    @objc private func dayTapped(_ recognizer: NSClickGestureRecognizer) {
        guard let raw = recognizer.view?.identifier?.rawValue, let offset = Int(raw) else { return }
        updateSelection(offset)
    }

    private func updateSelection(_ offset: Int) {
        selectedOffset = offset
        for (dayOffset, entry) in dayViews {
            if entry.isToday {
                entry.view.backgroundColor = TBStyle.appleCalendarRed
                entry.view.layer?.borderWidth = (dayOffset == selectedOffset) ? 1.0 : 0
                entry.view.layer?.borderColor = NSColor.white.cgColor
            } else if dayOffset == selectedOffset {
                entry.view.backgroundColor = TBStyle.pillBackgroundActive
                entry.view.layer?.borderWidth = 1.0
                entry.view.layer?.borderColor = TBStyle.appleCalendarRed.withAlphaComponent(0.9).cgColor
            } else {
                entry.view.backgroundColor = TBStyle.pillBackground
                entry.view.layer?.borderWidth = 0
            }
        }
    }

    private func centerToday(animated: Bool) {
        guard let scroll = scrollView, let target = todayView, let doc = scroll.documentView else { return }
        let targetFrame = target.convert(target.bounds, to: doc)
        let visibleWidth = scroll.contentView.bounds.width
        let maxScrollX = max(0, doc.bounds.width - visibleWidth)
        let desiredX = max(0, min(maxScrollX, targetFrame.midX - visibleWidth / 2))
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                scroll.contentView.animator().setBoundsOrigin(NSPoint(x: desiredX, y: 0))
            }
        } else {
            scroll.contentView.scroll(to: NSPoint(x: desiredX, y: 0))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
}
