import AppKit
import CDFRBridge

final class MediaWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .media
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.media")

    private let options: MediaOptions
    private var timer: Timer?
    private var titleLabel: NSTextField?
    private var playButton: NSButton?
    private var isPlaying = false

    init(options: MediaOptions) {
        self.options = options
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let prevBtn = makeIconButton("backward.fill", action: #selector(previousTapped))
        let playBtn = makeIconButton("play.fill", action: #selector(playPauseTapped))
        let nextBtn = makeIconButton("forward.fill", action: #selector(nextTapped))

        let title = TBStyle.makeLabel(
            "",
            font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
            color: TBStyle.primaryText,
            alignment: .left
        )
        title.isHidden = true
        let maxW = title.widthAnchor.constraint(lessThanOrEqualToConstant: CGFloat(max(50, min(180, options.maxTitleWidth))))
        maxW.isActive = true

        var views: [NSView] = [prevBtn, playBtn, nextBtn]
        if options.showTitle {
            views.append(title)
        }

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        self.playButton = playBtn
        self.titleLabel = title
        item.view = pill
        return item
    }

    private func makeIconButton(_ symbol: String, action: Selector) -> NSButton {
        let btn = NSButton(
            image: TBStyle.symbolImage(symbol, pointSize: 11.5, weight: .medium, color: .white) ?? NSImage(),
            target: self,
            action: action
        )
        btn.isBordered = false
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 24),
            btn.heightAnchor.constraint(equalToConstant: 26)
        ])
        return btn
    }

    func start() {
        stop()
        refreshNowPlaying()
        let timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshNowPlaying()
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refreshNowPlaying() {
        TBMediaFetchNowPlaying { [weak self] title, _, playing in
            guard let self = self else { return }
            self.isPlaying = playing
            self.playButton?.image = TBStyle.symbolImage(
                playing ? "pause.fill" : "play.fill",
                pointSize: 11.5,
                weight: .medium,
                color: .white
            )

            if let label = self.titleLabel, self.options.showTitle {
                let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                label.stringValue = trimmed
                label.isHidden = trimmed.isEmpty
            }
        }
    }

    @objc private func previousTapped() {
        _ = TBMediaSendCommand(5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    @objc private func playPauseTapped() {
        _ = TBMediaSendCommand(2)
        isPlaying.toggle()
        playButton?.image = TBStyle.symbolImage(
            isPlaying ? "pause.fill" : "play.fill",
            pointSize: 11.5,
            weight: .medium,
            color: .white
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    @objc private func nextTapped() {
        _ = TBMediaSendCommand(4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNowPlaying()
        }
    }
}
