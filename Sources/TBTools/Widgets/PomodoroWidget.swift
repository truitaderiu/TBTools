import AppKit

final class PomodoroWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .pomodoro
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.pomodoro")

    private let options: PomodoroOptions
    private weak var detailPresenter: TouchBarDetailPresenter?
    private var timer: Timer?
    private var pill: TBPillContainerView?
    private var iconView: NSImageView?
    private var timeLabel: NSTextField?

    private var isBreak = false
    private var isRunning = false
    private var remainingSeconds: Int

    init(options: PomodoroOptions, detailPresenter: TouchBarDetailPresenter?) {
        self.options = options
        self.detailPresenter = detailPresenter
        self.remainingSeconds = max(1, options.workMinutes) * 60
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown

        let label = TBStyle.makeLabel(
            formatTime(remainingSeconds),
            font: TBStyle.monoFont(size: 12, weight: .medium),
            color: TBStyle.primaryText,
            alignment: .center
        )

        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 14),
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
        pill.addGestureRecognizer(click)

        let longPress = NSPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        pill.addGestureRecognizer(longPress)

        self.pill = pill
        self.iconView = icon
        self.timeLabel = label
        updateDisplay()

        item.view = pill
        return item
    }

    func start() {
        updateDisplay()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    @objc private func handleTap() {
        if isRunning {
            pauseTimer()
        } else {
            startTimer()
        }
    }

    @objc private func handleLongPress(_ recognizer: NSPressGestureRecognizer) {
        guard recognizer.state == .began, let presenter = detailPresenter else { return }
        let session = PomodoroDetailSession(
            breakMinutes: options.breakMinutes,
            onSelectMinutes: { [weak self] minutes, isBreakMode, autoStart in
                guard let self = self else { return }
                self.pauseTimer()
                self.isBreak = isBreakMode
                self.remainingSeconds = max(1, minutes) * 60
                self.updateDisplay()
                if autoStart {
                    self.startTimer()
                }
            },
            onReset: { [weak self] in
                guard let self = self else { return }
                self.pauseTimer()
                self.remainingSeconds = max(1, self.isBreak ? self.options.breakMinutes : self.options.workMinutes) * 60
                self.updateDisplay()
            },
            presenter: presenter
        )
        presenter.presentDetail(session)
    }

    private func startTimer() {
        guard !isRunning else { return }
        if remainingSeconds <= 0 {
            remainingSeconds = max(1, isBreak ? options.breakMinutes : options.workMinutes) * 60
        }
        isRunning = true
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        updateDisplay()
    }

    private func pauseTimer() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        updateDisplay()
    }

    private func tick() {
        if remainingSeconds > 1 {
            remainingSeconds -= 1
            updateDisplay()
        } else {
            pauseTimer()
            if options.playSound {
                NSSound(named: NSSound.Name("Glass"))?.play()
            }
            isBreak.toggle()
            remainingSeconds = max(1, isBreak ? options.breakMinutes : options.workMinutes) * 60
            updateDisplay()
        }
    }

    private func formatTime(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private func updateDisplay() {
        guard let pill = pill, let iconView = iconView, let timeLabel = timeLabel else { return }
        timeLabel.stringValue = formatTime(remainingSeconds)

        if isRunning {
            let tint = isBreak ? TBStyle.accentGreen : TBStyle.accentAmber
            iconView.image = TBStyle.symbolImage("timer", pointSize: 12, weight: .semibold, color: tint)
            pill.backgroundColor = tint.withAlphaComponent(0.24)
            timeLabel.textColor = .white
        } else {
            let tint = isBreak ? TBStyle.accentGreen : TBStyle.secondaryText
            iconView.image = TBStyle.symbolImage("timer", pointSize: 12, weight: .medium, color: tint)
            pill.backgroundColor = TBStyle.pillBackground
            timeLabel.textColor = TBStyle.primaryText
        }
    }
}

// MARK: - Pomodoro Presets Detail Sub-Bar

private final class PomodoroDetailSession: NSObject, TouchBarDetailSession {
    private let breakMinutes: Int
    private let onSelectMinutes: (Int, Bool, Bool) -> Void
    private let onReset: () -> Void
    private weak var presenter: TouchBarDetailPresenter?

    private let rowID = NSTouchBarItem.Identifier("com.sage.tbtools.detail.pomo.row")

    var itemIdentifiers: [NSTouchBarItem.Identifier] {
        [rowID]
    }

    init(
        breakMinutes: Int,
        onSelectMinutes: @escaping (Int, Bool, Bool) -> Void,
        onReset: @escaping () -> Void,
        presenter: TouchBarDetailPresenter
    ) {
        self.breakMinutes = breakMinutes
        self.onSelectMinutes = onSelectMinutes
        self.onReset = onReset
        self.presenter = presenter
        super.init()
    }

    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == rowID else { return nil }
        let item = NSCustomTouchBarItem(identifier: rowID)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        let presets: [(String, Int, NSColor)] = [
            ("15m", 15, TBStyle.pillBackgroundActive),
            ("25m", 25, TBStyle.accentAmber.withAlphaComponent(0.32)),
            ("50m", 50, TBStyle.pillBackgroundActive),
            ("Descans (\(breakMinutes)m)", breakMinutes, TBStyle.accentGreen.withAlphaComponent(0.28))
        ]

        for (index, p) in presets.enumerated() {
            let btn = TBButton(title: p.0, target: self, action: #selector(presetTapped(_:)))
            btn.tag = index
            btn.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            btn.pillBackgroundColor = p.2
            NSLayoutConstraint.activate([
                btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
                btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 48)
            ])
            stack.addArrangedSubview(btn)
        }

        let resetBtn = TBButton(title: "Reiniciar", target: self, action: #selector(resetTapped))
        resetBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        resetBtn.pillBackgroundColor = TBStyle.accentRed.withAlphaComponent(0.26)
        NSLayoutConstraint.activate([
            resetBtn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
            resetBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 66)
        ])
        stack.addArrangedSubview(resetBtn)

        item.view = stack
        return item
    }

    func start() {}
    func stop() {}

    @objc private func presetTapped(_ sender: NSButton) {
        switch sender.tag {
        case 0: onSelectMinutes(15, false, true)
        case 1: onSelectMinutes(25, false, true)
        case 2: onSelectMinutes(50, false, true)
        case 3: onSelectMinutes(breakMinutes, true, true)
        default: break
        }
        presenter?.dismissDetail()
    }

    @objc private func resetTapped() {
        onReset()
        presenter?.dismissDetail()
    }
}
