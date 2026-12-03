import Foundation

enum HapticVolume {
    static let key = "hapticVolumePercent"
    static let defaultPercent = 70.0

    static func percent(in defaults: UserDefaults) -> Double {
        readPercent(key, in: defaults) ?? defaultPercent
    }

    static func readPercent(_ key: String, in defaults: UserDefaults) -> Double? {
        guard let stored = defaults.object(forKey: key) as? NSNumber,
              stored.doubleValue.isFinite else { return nil }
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
        case .rhythm(let rhythm): rhythm.durationMS / 1000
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
            rhythm.taps.map { tap in
                Pulse(Double(tap.timeMS) / rhythm.durationMS,
                      width: tap.widthMS, amplitude: 36 * Double(tap.strength) / 100)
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

struct ExplorerRhythm: Hashable {
    struct Tap: Hashable {
        var timeMS: Int
        var strength: Int
        var widthMS = ExplorerRhythm.defaultWidthMS

        var peakTimeMS: Double { Double(timeMS) + widthMS / 2 }
        var endTimeMS: Double { Double(timeMS) + widthMS }
    }

    static let savedKey = "explorerRhythm"
    static let assignment = "myRhythm"
    // Normalized Gaussian used for the editor curve and the pitched pulse's amplitude envelope.
    static func envelope(at position: Double) -> Double {
        let edge = exp(-4.5)
        return (exp(-4.5 * position * position) - edge) / (1 - edge)
    }

    static let defaultWidthMS = 6.0
    // A 10.5 ms pulse occupies 252 of the duration field's 255 ticks on the 24 kHz encoder.
    static let widthRangeMS = 1.0...10.5
    static let widthStepMS = 0.5
    static let toneRangeHz = 100...2400
    var toneHz: Int?
    static let minimumGapMS = 35
    static let lastTimeMS = 660
    static let strengthRange = 10...100
    private static let maximumTaps = lastTimeMS / minimumGapMS + 1
    private static let maximumEncodedBytes =
        "rhythm4/\(toneRangeHz.upperBound)/".utf8.count + maximumTaps * "\(lastTimeMS):\(strengthRange.upperBound):\(widthRangeMS.upperBound),".utf8.count
    private(set) var taps = [Tap(timeMS: 0, strength: 85), Tap(timeMS: 90, strength: 45)]

    var durationMS: Double { taps[taps.count - 1].endTimeMS }
    var encoded: String {
        if taps.contains(where: { $0.widthMS != Self.defaultWidthMS }) {
            return "rhythm4/\(toneHz ?? 0)/" + taps.map { "\($0.timeMS):\($0.strength):\($0.widthMS)" }.joined(separator: ",")
        }
        let prefix = toneHz.map { "rhythm3/\($0)/" } ?? "rhythm2/"
        return prefix + taps.map { "\($0.timeMS):\($0.strength)" }.joined(separator: ",")
    }

    init() {}

    init?(encoded: String) {
        guard encoded.utf8.count <= Self.maximumEncodedBytes else { return nil }
        let parts = encoded.split(separator: "/", omittingEmptySubsequences: false)
        let decoded: [Tap]
        if parts.count == 3, parts[0] == "rhythm", let spacing = Int(parts[1]), (35...220).contains(spacing) {
            let strengths = parts[2].split(separator: ",", omittingEmptySubsequences: false)
            guard (1...4).contains(strengths.count) else { return nil }
            decoded = strengths.enumerated().compactMap { index, value in
                Int(value).map { Tap(timeMS: index * spacing, strength: $0) }
            }
            guard decoded.count == strengths.count else { return nil }
        } else {
            let tapList: Substring
            let includesWidths = parts[0] == "rhythm4"
            if parts.count == 2, parts[0] == "rhythm2" {
                tapList = parts[1]
            } else if parts.count == 3, parts[0] == "rhythm3" || includesWidths,
                      let hz = Int(parts[1]), Self.toneRangeHz.contains(hz) || (includesWidths && hz == 0) {
                toneHz = hz == 0 ? nil : hz
                tapList = parts[2]
            } else { return nil }
            let points = tapList.split(separator: ",", omittingEmptySubsequences: false)
            decoded = points.compactMap { point in
                let fields = point.split(separator: ":", omittingEmptySubsequences: false)
                guard fields.count == (includesWidths ? 3 : 2),
                      let time = Int(fields[0]), let strength = Int(fields[1]) else { return nil }
                var tap = Tap(timeMS: time, strength: strength)
                if includesWidths {
                    guard let width = Double(fields[2]), Self.widthRangeMS.contains(width),
                          width.truncatingRemainder(dividingBy: Self.widthStepMS) == 0 else { return nil }
                    tap.widthMS = width
                }
                return tap
            }
            guard decoded.count == points.count else { return nil }
        }
        guard (1...Self.maximumTaps).contains(decoded.count),
              decoded.allSatisfy({ (0...Self.lastTimeMS).contains($0.timeMS) && Self.strengthRange.contains($0.strength) }),
              zip(decoded, decoded.dropFirst()).allSatisfy({ $1.timeMS - $0.timeMS >= Self.minimumGapMS }) else { return nil }
        taps = decoded
    }

    func timeRange(for index: Int) -> ClosedRange<Int> {
        let first = index == 0 ? 0 : taps[index - 1].timeMS + Self.minimumGapMS
        let last = index == taps.count - 1 ? Self.lastTimeMS : taps[index + 1].timeMS - Self.minimumGapMS
        return first...last
    }

    mutating func move(_ index: Int, timeMS: Int, strength: Int) {
        let range = timeRange(for: index)
        taps[index].timeMS = min(range.upperBound, max(range.lowerBound, timeMS))
        taps[index].strength = min(Self.strengthRange.upperBound, max(Self.strengthRange.lowerBound, strength))
    }

    mutating func setWidth(_ widthMS: Double, for index: Int) {
        guard widthMS.isFinite else { return }
        let rounded = (widthMS / Self.widthStepMS).rounded() * Self.widthStepMS
        taps[index].widthMS = min(Self.widthRangeMS.upperBound, max(Self.widthRangeMS.lowerBound, rounded))
    }

    var suggestedTapTimeMS: Int? {
        let gap = Self.minimumGapMS
        let times = [-gap] + taps.map(\.timeMS) + [Self.lastTimeMS + gap]
        guard let (start, end) = zip(times, times.dropFirst()).max(by: { $0.1 - $0.0 < $1.1 - $1.0 }),
              end - start >= 2 * gap else { return nil }
        return (start + end) / 2
    }

    mutating func addTap(timeMS: Int, strength: Int) -> Int? {
        guard (0...Self.lastTimeMS).contains(timeMS),
              taps.allSatisfy({ abs($0.timeMS - timeMS) >= Self.minimumGapMS }) else { return nil }
        let index = taps.firstIndex { $0.timeMS > timeMS } ?? taps.endIndex
        taps.insert(Tap(timeMS: timeMS, strength: strength), at: index)
        move(index, timeMS: timeMS, strength: strength)
        return index
    }

    mutating func removeTap(at index: Int) {
        guard taps.count > 1 else { return }
        taps.remove(at: index)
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
    private var volumeKey: String { "volume." + rawValue }

    func volumeOverride(in defaults: UserDefaults) -> Double? {
        HapticVolume.readPercent(volumeKey, in: defaults)
    }

    func setVolumeOverride(_ percent: Double?, in defaults: UserDefaults) {
        if let percent { defaults.set(percent, forKey: volumeKey) }
        else { defaults.removeObject(forKey: volumeKey) }
    }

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
