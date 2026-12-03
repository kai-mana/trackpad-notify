import Foundation

enum HapticVolume {
    static let key = "hapticVolumePercent"
    static let defaultPercent = 70.0

    static func percent(in defaults: UserDefaults) -> Double {
        guard let stored = defaults.object(forKey: key) as? NSNumber,
              stored.doubleValue.isFinite else { return defaultPercent }
        return min(100, max(0, stored.doubleValue))
    }
}

enum HapticPattern: String, CaseIterable {
    case mediumTap, softTick, knock, doubleTap, heartbeat, echo, ripple
    case flam, crescendo, gallop, twoPairs

    var title: String {
        switch self {
        case .mediumTap: "Medium Tap"
        case .softTick: "Soft Tick"
        case .knock: "Knock"
        case .doubleTap: "Double Tap"
        case .heartbeat: "Heartbeat"
        case .echo: "Echo"
        case .ripple: "Ripple"
        case .flam: "Flam"
        case .crescendo: "Crescendo"
        case .gallop: "Gallop"
        case .twoPairs: "Two Pairs"
        }
    }

    var profileDuration: TimeInterval {
        switch self {
        case .flam: 0.120
        case .crescendo: 0.320
        case .gallop: 0.260
        case .twoPairs: 0.360
        default: 0.180 // Original Haptics Playground reference duration.
        }
    }

    struct Pulse {
        let position: Double
        let widthMilliseconds: Double
        let amplitude: Double

        init(_ position: Double, width: Double, amplitude: Double) {
            self.position = position
            widthMilliseconds = width
            self.amplitude = amplitude
        }
    }

    var pulses: [Pulse] {
        switch self {
        case .mediumTap: [] // Built-in actuator waveform.
        case .softTick: [Pulse(0, width: 5, amplitude: 23)]
        case .knock: [Pulse(0, width: 7, amplitude: 36)]
        case .doubleTap: [Pulse(0, width: 5, amplitude: 28), Pulse(0.36, width: 5, amplitude: 27)]
        case .heartbeat: [Pulse(0, width: 7, amplitude: 35), Pulse(0.22, width: 5, amplitude: 21)]
        case .echo: [Pulse(0, width: 6, amplitude: 33), Pulse(0.68, width: 5, amplitude: 16)]
        case .ripple: [Pulse(0, width: 6, amplitude: 32), Pulse(0.26, width: 5, amplitude: 24),
                       Pulse(0.60, width: 4.5, amplitude: 17)]
        case .flam: [Pulse(0, width: 4, amplitude: 16), Pulse(0.24, width: 8, amplitude: 36)]
        case .crescendo: [Pulse(0, width: 4.5, amplitude: 15), Pulse(0.35, width: 6, amplitude: 24),
                          Pulse(0.70, width: 8, amplitude: 36)]
        case .gallop: [Pulse(0, width: 5, amplitude: 24), Pulse(0.20, width: 5, amplitude: 24),
                       Pulse(0.72, width: 8, amplitude: 35)]
        case .twoPairs: [Pulse(0, width: 5, amplitude: 30), Pulse(0.16, width: 4, amplitude: 21),
                         Pulse(0.65, width: 5, amplitude: 30), Pulse(0.81, width: 4, amplitude: 21)]
        }
    }
}

enum NotificationSource: String, CaseIterable {
    case zulip = "Zulip", chatGPT = "ChatGPT", question = "Question", approval = "Approval"

    var title: String {
        switch self {
        case .zulip: "Zulip"
        case .chatGPT: "ChatGPT · Turn finished"
        case .question: "ChatGPT · Question for you"
        case .approval: "ChatGPT · Approval needed"
        }
    }

    var defaultPattern: HapticPattern {
        switch self {
        case .zulip: .mediumTap
        case .chatGPT: .ripple
        case .question: .doubleTap
        case .approval: .knock
        }
    }

    func color(in defaults: UserDefaults) -> TapColor {
        if let saved = defaults.string(forKey: "color." + rawValue).flatMap(TapColor.init(rawValue:)) { return saved }
        switch self {
        case .question: return .blue
        case .approval: return .amber
        default: return .red
        }
    }

    private var patternKey: String { "pattern." + rawValue }

    func pattern(in defaults: UserDefaults) -> HapticPattern {
        defaults.string(forKey: patternKey).flatMap(HapticPattern.init(rawValue:)) ?? defaultPattern
    }

    func assign(_ pattern: HapticPattern, in defaults: UserDefaults) {
        defaults.set(pattern.rawValue, forKey: patternKey)
    }
}


enum TapColor: String, CaseIterable {
    case red = "Red", blue = "Blue", amber = "Amber", green = "Green", purple = "Purple"
}
