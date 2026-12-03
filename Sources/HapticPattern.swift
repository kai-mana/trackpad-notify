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

enum HapticPattern: Hashable {
    case mediumTap, softTick, knock, doubleTap, heartbeat, echo, ripple
    case flam, crescendo, gallop, twoPairs

    case rhythm(ExplorerRhythm)

    private static let catalog: [(String, HapticPattern)] = [
        ("mediumTap", .mediumTap), ("softTick", .softTick), ("knock", .knock),
        ("doubleTap", .doubleTap), ("heartbeat", .heartbeat), ("echo", .echo),
        ("ripple", .ripple), ("flam", .flam), ("crescendo", .crescendo),
        ("gallop", .gallop), ("twoPairs", .twoPairs)
    ]
    static let presets = catalog.map { $0.1 }

    init?(rawValue: String) {
        if let rhythm = ExplorerRhythm(encoded: rawValue) { self = .rhythm(rhythm) }
        else if let entry = Self.catalog.first(where: { $0.0 == rawValue }) { self = entry.1 }
        else { return nil }
    }

    var rawValue: String {
        if case .rhythm(let rhythm) = self { return rhythm.encoded }
        return Self.catalog.first { $0.1 == self }!.0
    }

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
        case .rhythm: "My Rhythm"
        }
    }

    var profileDuration: TimeInterval {
        switch self {
        case .rhythm(let rhythm): Double(rhythm.durationMS) / 1000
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
        case .rhythm(let rhythm):
            rhythm.strengths.enumerated().map { i, strength in
                Pulse(Double(i * rhythm.spacingMS) / Double(rhythm.durationMS),
                      width: Double(ExplorerRhythm.widthMS), amplitude: 36 * Double(strength) / 100)
            }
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

// Only bounded, evenly spaced Gaussian pulses reach the helper, including from its CLI.
struct ExplorerRhythm: Hashable {
    static let savedKey = "explorerRhythm"
    static let assignment = "myRhythm"
    static let widthMS = 6
    static let spacingRange = 35...220
    static let strengthRange = 10...100
    var spacingMS = 90
    var strengths = [85, 45]

    var durationMS: Int { (strengths.count - 1) * spacingMS + Self.widthMS }
    var encoded: String {
        "rhythm/\(spacingMS)/" + strengths.map(String.init).joined(separator: ",")
    }

    init() {}

    init?(encoded: String) {
        guard encoded.utf8.count < 40 else { return nil }
        let parts = encoded.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "rhythm", let spacing = Int(parts[1]),
              Self.spacingRange.contains(spacing) else { return nil }
        let values = parts[2].split(separator: ",", omittingEmptySubsequences: false)
        let levels = values.compactMap { Int($0) }
        guard (1...4).contains(values.count), levels.count == values.count,
              levels.allSatisfy(Self.strengthRange.contains) else { return nil }
        spacingMS = spacing
        strengths = levels
    }

    mutating func setCount(_ count: Int) {
        guard (1...4).contains(count) else { return }
        if count < strengths.count {
            strengths.removeLast(strengths.count - count)
        } else {
            strengths.append(contentsOf: repeatElement(strengths.last ?? 70, count: count - strengths.count))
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
        let id = defaults.string(forKey: patternKey)
        if id == ExplorerRhythm.assignment {
            return defaults.string(forKey: ExplorerRhythm.savedKey).flatMap(ExplorerRhythm.init(encoded:)).map(HapticPattern.rhythm) ?? defaultPattern
        }
        return id.flatMap(HapticPattern.init(rawValue:)) ?? defaultPattern
    }

    func assign(_ pattern: HapticPattern, in defaults: UserDefaults) {
        if case .rhythm = pattern { defaults.set(ExplorerRhythm.assignment, forKey: patternKey) }
        else { defaults.set(pattern.rawValue, forKey: patternKey) }
    }
}


enum TapColor: String, CaseIterable {
    case red = "Red", blue = "Blue", amber = "Amber", green = "Green", purple = "Purple"
}
