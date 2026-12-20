import AppKit
import AudioToolbox
import CoreAudio
import CDFRBridge

final class VolumeBrightnessWidget: NSObject, TouchBarWidget {
    let kind: WidgetKind = .volumeBrightness
    let identifier = NSTouchBarItem.Identifier("com.sage.tbtools.widget.volumeBrightness")

    private let options: VolumeBrightnessOptions
    private var timer: Timer?
    private var volumeSlider: NSSlider?
    private var muteButton: NSButton?
    private var brightnessSlider: NSSlider?
    private var isAdjustingVolume = false
    private var isAdjustingBrightness = false

    init(options: VolumeBrightnessOptions) {
        self.options = options
        super.init()
    }

    func makeTouchBarItem() -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let pill = TBPillContainerView()

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        if options.showBrightness {
            let icon = NSImageView(image: TBStyle.symbolImage("sun.max.fill", pointSize: 11.5, color: .white) ?? NSImage())
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.widthAnchor.constraint(equalToConstant: 15).isActive = true

            let slider = NSSlider(value: 0.5, minValue: 0.0, maxValue: 1.0, target: self, action: #selector(brightnessChanged(_:)))
            slider.isContinuous = true
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.widthAnchor.constraint(equalToConstant: 68).isActive = true

            stack.addArrangedSubview(icon)
            stack.addArrangedSubview(slider)
            self.brightnessSlider = slider
        }

        if options.showVolume {
            let btn = NSButton(
                image: TBStyle.symbolImage("speaker.wave.2.fill", pointSize: 11.5, color: .white) ?? NSImage(),
                target: self,
                action: #selector(muteTapped)
            )
            btn.isBordered = false
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.widthAnchor.constraint(equalToConstant: 20).isActive = true

            let slider = NSSlider(value: 0.5, minValue: 0.0, maxValue: 1.0, target: self, action: #selector(volumeChanged(_:)))
            slider.isContinuous = true
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.widthAnchor.constraint(equalToConstant: 68).isActive = true

            stack.addArrangedSubview(btn)
            stack.addArrangedSubview(slider)
            self.muteButton = btn
            self.volumeSlider = slider
        }

        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: TBStyle.barHeight)
        ])

        syncControls()
        item.view = pill
        return item
    }

    func start() {
        stop()
        syncControls()
        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.syncControls()
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func syncControls() {
        if options.showBrightness, !isAdjustingBrightness, let slider = brightnessSlider {
            var level: Float = 0
            if TBGetBuiltInBrightness(&level) {
                slider.doubleValue = Double(level)
            }
        }

        if options.showVolume, !isAdjustingVolume, let slider = volumeSlider {
            let vol = getSystemVolume()
            let muted = isSystemMuted()
            slider.doubleValue = Double(vol)
            updateMuteIcon(volume: vol, muted: muted)
        }
    }

    private func updateMuteIcon(volume: Float, muted: Bool) {
        let name: String
        let color: NSColor
        if muted || volume <= 0.001 {
            name = "speaker.slash.fill"
            color = TBStyle.accentRed
        } else if volume < 0.35 {
            name = "speaker.wave.1.fill"
            color = .white
        } else if volume < 0.7 {
            name = "speaker.wave.2.fill"
            color = .white
        } else {
            name = "speaker.wave.3.fill"
            color = .white
        }
        muteButton?.image = TBStyle.symbolImage(name, pointSize: 11.5, color: color)
    }

    @objc private func brightnessChanged(_ sender: NSSlider) {
        isAdjustingBrightness = true
        _ = TBSetBuiltInBrightness(Float(sender.doubleValue))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.isAdjustingBrightness = false
        }
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        isAdjustingVolume = true
        let vol = Float(sender.doubleValue)
        setSystemVolume(vol)
        if vol > 0.01 && isSystemMuted() {
            setSystemMuted(false)
        }
        updateMuteIcon(volume: vol, muted: isSystemMuted())
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.isAdjustingVolume = false
        }
    }

    @objc private func muteTapped() {
        let muted = !isSystemMuted()
        setSystemMuted(muted)
        updateMuteIcon(volume: getSystemVolume(), muted: muted)
    }

    // MARK: - CoreAudio Helpers

    private func defaultOutputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : nil
    }

    private func getSystemVolume() -> Float {
        guard let device = defaultOutputDevice() else { return 0 }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume)
        return status == noErr ? volume : 0
    }

    private func setSystemVolume(_ volume: Float) {
        guard let device = defaultOutputDevice() else { return }
        var clamped = max(0, min(1, volume))
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(device, &address, 0, nil, size, &clamped)
    }

    private func isSystemMuted() -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)
        return status == noErr && muted != 0
    }

    private func setSystemMuted(_ muted: Bool) {
        guard let device = defaultOutputDevice() else { return }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(device, &address, 0, nil, size, &value)
    }
}
