import AppKit
import IOKit.pwr_mgt
import CDFRBridge

final class QuickActionsWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .quickActions
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.quickActions")

    private let options: QuickActionsOptions
    private let onToggleNative: () -> Void
    private var caffeinateButton: TBButton?
    private var assertionID: IOPMAssertionID = 0
    private var isCaffeinated = false

    init(options: QuickActionsOptions, onToggleNative: @escaping () -> Void) {
        self.options = options
        self.onToggleNative = onToggleNative
        super.init()
    }

    deinit {
        releaseCaffeinate()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        if options.showCaffeinate {
            let btn = makeActionButton("cup.and.saucer", action: #selector(toggleCaffeinate))
            self.caffeinateButton = btn
            updateCaffeinateAppearance()
            stack.addArrangedSubview(btn)
        }

        if options.showLock {
            stack.addArrangedSubview(makeActionButton("lock.fill", action: #selector(lockScreen)))
        }

        if options.showScreenshot {
            stack.addArrangedSubview(makeActionButton("camera.viewfinder", action: #selector(takeScreenshot)))
        }

        if options.showToggleNative {
            stack.addArrangedSubview(makeActionButton("rectangle.bottomthird.inset.filled", action: #selector(toggleNativeBar)))
        }

        item.view = stack
        return item
    }

    private func makeActionButton(_ symbol: String, action: Selector) -> TBButton {
        let btn = TBButton(
            image: TBStyle.symbolImage(symbol, pointSize: 12.5, weight: .medium, color: .white),
            target: self,
            action: action
        )
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 32),
            btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])
        return btn
    }

    func start() {}

    func stop() {
        releaseCaffeinate()
    }

    @objc private func toggleCaffeinate() {
        if isCaffeinated {
            releaseCaffeinate()
        } else {
            let reason = "TBTools: evita el repòs" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypeNoDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertionID
            )
            if result == kIOReturnSuccess {
                isCaffeinated = true
            }
        }
        updateCaffeinateAppearance()
    }

    private func releaseCaffeinate() {
        guard isCaffeinated else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        isCaffeinated = false
        updateCaffeinateAppearance()
    }

    private func updateCaffeinateAppearance() {
        guard let btn = caffeinateButton else { return }
        let symbol = isCaffeinated ? "cup.and.saucer.fill" : "cup.and.saucer"
        let tint = isCaffeinated ? TBStyle.accentAmber : NSColor.white
        btn.image = TBStyle.symbolImage(symbol, pointSize: 12.5, weight: .medium, color: tint)
        btn.pillBackgroundColor = isCaffeinated
            ? TBStyle.accentAmber.withAlphaComponent(0.28)
            : TBStyle.pillBackground
    }

    @objc private func lockScreen() {
        _ = TBLockScreenImmediate()
    }

    @objc private func takeScreenshot() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-c"]
        do {
            try process.run()
        } catch {
            NSLog("TBTools: error executant screencapture: \(error.localizedDescription)")
        }
    }

    @objc private func toggleNativeBar() {
        onToggleNative()
    }
}
