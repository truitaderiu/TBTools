import AppKit

enum TBStyle {
    static let barHeight: CGFloat = 30
    static let pillCornerRadius: CGFloat = 6
    static let pillBackground = NSColor(white: 0.22, alpha: 0.92)
    static let pillBackgroundActive = NSColor(white: 0.36, alpha: 1.0)
    static let primaryText = NSColor.white
    static let secondaryText = NSColor(white: 0.72, alpha: 1.0)
    static let accentAmber = NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.18, alpha: 1.0)
    static let accentGreen = NSColor(calibratedRed: 0.32, green: 0.85, blue: 0.45, alpha: 1.0)
    static let accentOrange = NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.15, alpha: 1.0)
    static let accentRed = NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.30, alpha: 1.0)
    static let appleCalendarRed = NSColor(calibratedRed: 1.0, green: 0.231, blue: 0.188, alpha: 1.0)
    static let accentBlue = NSColor(calibratedRed: 0.38, green: 0.72, blue: 1.0, alpha: 1.0)

    static func monoFont(size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func symbolImage(
        _ name: String,
        pointSize: CGFloat = 13,
        weight: NSFont.Weight = .medium,
        color: NSColor? = nil
    ) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        guard let configured = base.withSymbolConfiguration(config) else {
            return base
        }
        if let color = color {
            let colorConfig = NSImage.SymbolConfiguration(hierarchicalColor: color)
            return configured.withSymbolConfiguration(colorConfig) ?? configured
        }
        return configured
    }

    static func makeLabel(
        _ text: String = "",
        font: NSFont,
        color: NSColor = primaryText,
        alignment: NSTextAlignment = .left
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.alignment = alignment
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }
}

class TBPillContainerView: NSView {
    var backgroundColor: NSColor = TBStyle.pillBackground {
        didSet {
            needsDisplay = true
            layer?.backgroundColor = backgroundColor.cgColor
        }
    }

    var cornerRadius: CGFloat = TBStyle.pillCornerRadius {
        didSet {
            layer?.cornerRadius = cornerRadius
        }
    }

    init(backgroundColor: NSColor = TBStyle.pillBackground, cornerRadius: CGFloat = TBStyle.pillCornerRadius) {
        self.backgroundColor = backgroundColor
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = backgroundColor.cgColor
        layer?.cornerRadius = cornerRadius
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: TBStyle.barHeight)
    }

    override func updateLayer() {
        layer?.backgroundColor = backgroundColor.cgColor
        layer?.cornerRadius = cornerRadius
    }
}

final class TBButton: NSButton {
    var pillBackgroundColor: NSColor = TBStyle.pillBackground {
        didSet {
            layer?.backgroundColor = pillBackgroundColor.cgColor
        }
    }

    init(title: String = "", image: NSImage? = nil, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.title = title
        self.image = image
        self.target = target
        self.action = action
        self.isBordered = false
        self.bezelStyle = .rounded
        self.wantsLayer = true
        self.layer?.cornerRadius = TBStyle.pillCornerRadius
        self.layer?.backgroundColor = TBStyle.pillBackground.cgColor
        self.contentTintColor = .white
        self.translatesAutoresizingMaskIntoConstraints = false
        self.setButtonType(.momentaryPushIn)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        super.updateLayer()
        layer?.backgroundColor = pillBackgroundColor.cgColor
    }
}
