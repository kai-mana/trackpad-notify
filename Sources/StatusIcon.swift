import AppKit

@MainActor
final class StatusIcon {
    private let button: NSStatusBarButton
    private var appearanceObservation: NSKeyValueObservation?
    private var waitingColor: TapColor?
    private var beatColor: TapColor = .red
    private var beat: CGFloat = 0
    private var fillBeat: CGFloat = 0
    private var pulse: Task<Void, Never>?

    init(button: NSStatusBarButton) {
        self.button = button
        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.draw() }
        }
        update(count: 0)
        draw()
    }

    func update(count: Int, color: TapColor? = nil) {
        let detail = count == 1 ? "1 tap waiting for touch" : "\(count) taps waiting for touch"
        button.toolTip = count == 0 ? "Trackpad Notify" : "Trackpad Notify · \(detail)"
        button.setAccessibilityLabel("Trackpad Notify")
        button.setAccessibilityValue(count == 0 ? "No taps waiting" : detail)
        if waitingColor != color {
            waitingColor = color
            draw()
        }
    }

    func didActuate(strength: CGFloat, color: TapColor) {
        pulse?.cancel()
        beatColor = color
        fillBeat = 0
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            beat = 0
            draw()
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        beat = strength
        draw()
        pulse = Task {
            let attack = 0.018
            let duration = 0.080
            var reachedPeak = false
            while true {
                do { try await Task.sleep(for: .milliseconds(8)) }
                catch { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let remaining = max(0, 1 - elapsed / duration)
                beat = strength * remaining * remaining
                if elapsed < attack {
                    fillBeat = strength * elapsed / attack
                } else if !reachedPeak && remaining > 0 {
                    fillBeat = strength
                    reachedPeak = true
                } else {
                    fillBeat = strength * max(0, (duration - elapsed) / (duration - attack))
                }
                draw()
                if remaining == 0 { return }
            }
        }
    }

    private func draw() {
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            button.image = Self.image(waiting: waitingColor, color: beatColor, beat: beat, fillBeat: fillBeat)
        }
    }

    static func image(waiting: TapColor?, color: TapColor, beat: CGFloat, fillBeat: CGFloat) -> NSImage {
        let ink = NSColor.labelColor.withAlphaComponent(1).cgColor
        let fill = color.ink.cgColor
        let tint = waiting?.ink.withAlphaComponent(0.58).cgColor
        return NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            let frame = CGRect(x: 1, y: 1.5, width: 18, height: 15)
            let radius: CGFloat = 4.5
            if let tint {
                context.setFillColor(tint)
                context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.fillPath()
            }
            if beat > 0 {
                // Scale the entire rounded contour about its center, including its corners.
                let scale = (1 + 2 * fillBeat) / 3
                let contour = frame.insetBy(dx: frame.width * (1 - scale) / 2,
                                            dy: frame.height * (1 - scale) / 2)
                context.saveGState()
                context.setAlpha(min(1, beat / 0.05))
                context.setFillColor(fill)
                context.addPath(CGPath(roundedRect: contour, cornerWidth: radius * scale,
                                       cornerHeight: radius * scale, transform: nil))
                context.fillPath()
                context.restoreGState()
            }

            context.setStrokeColor(ink)
            let height: CGFloat = 3.4 + 1.6 * beat
            let inset: CGFloat = 3
            context.setLineWidth(1.55 + 0.25 * beat)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: inset, y: 9))
            for point in [CGPoint(x: 5.8, y: 9), CGPoint(x: 8, y: 9 + height),
                          CGPoint(x: 10.5, y: 9 - height), CGPoint(x: 13, y: 9 + height * 0.45),
                          CGPoint(x: 14.4, y: 9), CGPoint(x: 20 - inset, y: 9)] {
                wave.addLine(to: point)
            }
            context.addPath(wave)
            context.strokePath()

            return true
        }
    }
}

extension TapColor {
    var ink: NSColor {
        switch self {
        case .red: .systemRed
        case .blue: .systemBlue
        case .amber: .systemOrange
        case .green: .systemGreen
        case .purple: .systemPurple
        }
    }
}
