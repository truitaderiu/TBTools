import AppKit
import ApplicationServices
import CoreGraphics

final class OpenAppsWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .openApps
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.openApps")

    private let options: OpenAppsOptions
    private var item: NSCustomTouchBarItem?
    private var scrollView: NSScrollView?
    private var stackView: NSStackView?
    private var observers: [NSObjectProtocol] = []
    private var isRunning = false

    init(options: OpenAppsOptions) {
        self.options = options
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),
            documentView.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        let scroll = NSScrollView()
        scroll.documentView = documentView
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.horizontalScrollElasticity = .automatic
        scroll.verticalScrollElasticity = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false

        scroll.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let widthMin = scroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 120)
        widthMin.priority = .defaultHigh
        NSLayoutConstraint.activate([
            widthMin,
            scroll.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        item.view = scroll
        self.item = item
        self.scrollView = scroll
        self.stackView = stack

        reloadApps()
        return item
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]

        for name in names {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reloadApps()
            }
            observers.append(obs)
        }

        reloadApps()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        let center = NSWorkspace.shared.notificationCenter
        for obs in observers {
            center.removeObserver(obs)
        }
        observers.removeAll()
    }

    private func reloadApps() {
        guard let stack = stackView else { return }

        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            guard app.activationPolicy == .regular else { return false }
            if !options.includeFinder && app.bundleIdentifier == "com.apple.finder" {
                return false
            }
            return true
        }.sorted { lhs, rhs in
            if lhs.bundleIdentifier == "com.apple.finder" { return true }
            if rhs.bundleIdentifier == "com.apple.finder" { return false }
            return (lhs.localizedName ?? "").localizedCaseInsensitiveCompare(rhs.localizedName ?? "") == .orderedAscending
        }

        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let iconDim = CGFloat(max(16, min(26, options.iconSize)))
        let buttonWidth = iconDim + 10

        for app in apps {
            let container = NSView()
            container.translatesAutoresizingMaskIntoConstraints = false
            container.wantsLayer = true
            container.layer?.cornerRadius = 6

            let isActive = app.processIdentifier == frontPID
            container.layer?.backgroundColor = isActive
                ? NSColor(white: 0.34, alpha: 0.95).cgColor
                : NSColor.clear.cgColor

            let btn = NSButton()
            btn.isBordered = false
            btn.bezelStyle = .regularSquare
            btn.imagePosition = .imageOnly
            btn.imageScaling = .scaleProportionallyDown
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.target = self
            btn.action = #selector(appTapped(_:))
            btn.tag = Int(app.processIdentifier)

            if let icon = app.icon?.copy() as? NSImage {
                icon.size = NSSize(width: iconDim, height: iconDim)
                btn.image = icon
            } else {
                btn.image = TBStyle.symbolImage("app.fill", pointSize: iconDim * 0.7)
            }
            btn.alphaValue = app.isHidden ? 0.45 : 1.0

            let longPress = NSPressGestureRecognizer(target: self, action: #selector(appLongPressed(_:)))
            longPress.minimumPressDuration = 0.45
            btn.addGestureRecognizer(longPress)

            container.addSubview(btn)

            var constraints: [NSLayoutConstraint] = [
                container.widthAnchor.constraint(equalToConstant: buttonWidth),
                container.heightAnchor.constraint(equalToConstant: TBStyle.barHeight),
                btn.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                btn.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: options.showActiveDot ? -1 : 0),
                btn.widthAnchor.constraint(equalToConstant: buttonWidth),
                btn.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
            ]

            if options.showActiveDot && isActive {
                let dot = NSView()
                dot.translatesAutoresizingMaskIntoConstraints = false
                dot.wantsLayer = true
                dot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.9).cgColor
                dot.layer?.cornerRadius = 1.5
                container.addSubview(dot)
                constraints.append(contentsOf: [
                    dot.widthAnchor.constraint(equalToConstant: 4),
                    dot.heightAnchor.constraint(equalToConstant: 2.5),
                    dot.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                    dot.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -1)
                ])
            }

            NSLayoutConstraint.activate(constraints)
            stack.addArrangedSubview(container)
        }
    }

    @objc private func appTapped(_ sender: NSButton) {
        let pid = pid_t(sender.tag)
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }

        if app.isActive && options.hideActiveOnTap {
            app.hide()
        } else {
            if app.isHidden {
                app.unhide()
            }
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    @objc private func appLongPressed(_ recognizer: NSPressGestureRecognizer) {
        guard recognizer.state == .began,
              let btn = recognizer.view as? NSButton else { return }
        let pid = pid_t(btn.tag)
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }

        if app.isHidden {
            app.unhide()
        }
        app.activate(options: [.activateIgnoringOtherApps])

        if AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                guard let source = CGEventSource(stateID: .hidSystemState),
                      let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x2D, keyDown: true),
                      let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x2D, keyDown: false) else {
                    return
                }
                keyDown.flags = .maskCommand
                keyUp.flags = .maskCommand
                keyDown.post(tap: .cghidEventTap)
                keyUp.post(tap: .cghidEventTap)
            }
        } else {
            if app.bundleIdentifier == "com.apple.finder" {
                NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
            } else {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
        }
    }
}
