import Foundation

@main @MainActor
enum PatternTests {
    static func main() async throws {
        let suite = "TrackpadNotifyTests." + UUID().uuidString
        let settings = UserDefaults(suiteName: suite)!
        defer { settings.removePersistentDomain(forName: suite) }
        precondition(HapticVolume.percent(in: settings) == 70)
        for percent in [0.0, 32.0, 70.0, 100.0] {
            settings.set(percent, forKey: HapticVolume.key)
            precondition(HapticVolume.percent(in: UserDefaults(suiteName: suite)!) == percent)
        }
        settings.set(150.0, forKey: HapticVolume.key)
        precondition(HapticVolume.percent(in: settings) == 100)
        precondition(NotificationSource.allCases.allSatisfy { $0.pattern(in: settings) == $0.defaultPattern })
        NotificationSource.zulip.assign(.heartbeat, in: settings)
        NotificationSource.chatGPT.assign(.ripple, in: settings)
        let reloaded = UserDefaults(suiteName: suite)!
        precondition(NotificationSource.zulip.pattern(in: reloaded) == .heartbeat)
        precondition(NotificationSource.chatGPT.pattern(in: reloaded) == .ripple)

        for preset in HapticPattern.presets {
            precondition(HapticPattern(rawValue: preset.rawValue) == preset)
        }
        let first = ExplorerRhythm()
        var second = first
        second.setCount(4)
        second.move(3, timeMS: 450, strength: 100)
        second.move(1, timeMS: 120, strength: 39)
        second.move(0, timeMS: 20, strength: 85)
        precondition(second.taps.map(\.timeMS) == [20, 120, 180, 450])
        precondition(second.taps.map(\.strength) == [85, 39, 45, 100])
        let legacy = ExplorerRhythm(encoded: "rhythm/145/85,39,78,45")!
        precondition(legacy.taps.map(\.timeMS) == [0, 145, 290, 435])
        precondition(ExplorerRhythm(encoded: legacy.encoded) == legacy)
        var bounded = second
        bounded.move(1, timeMS: 400, strength: 150)
        precondition(bounded.taps[1] == .init(timeMS: 145, strength: 100))
        bounded.move(1, timeMS: 0, strength: 0)
        precondition(bounded.taps[1] == .init(timeMS: 55, strength: 10))
        var end = ExplorerRhythm(encoded: "rhythm2/660:40")!
        end.setCount(4)
        precondition(end.taps.count == 4 && end.taps.last?.timeMS == 660)
        precondition(ExplorerRhythm(encoded: end.encoded) == end)
        end.setCount(1)
        precondition(end.taps.count == 1)
        precondition(HapticPattern(rawValue: second.encoded) == .rhythm(second))
        let edited = HapticPattern.rhythm(second)
        precondition(edited.pulses.count == 4 && edited.pulses.last?.amplitude == 36)
        for (tap, pulse) in zip(second.taps, edited.pulses) {
            precondition(abs(pulse.position * edited.profileDuration * 1000 - Double(tap.timeMS)) < 0.000001)
        }
        for invalid in ["rhythm/0/90", "rhythm/999/30", "rhythm/90/0", "rhythm/90/101",
                        "rhythm/90/", "rhythm/90/55,,45", "rhythm/90/10,10,10,10,10",
                        "rhythm2/", "rhythm2/0:85,", "rhythm2/660:101", "rhythm2/-1:10", "rhythm2/661:15",
                        "rhythm2/0:2", "rhythm2/0:85,34:45", "rhythm2/90:45,35:30", "rhythm2/0:85:1",
                        "rhythm2/0:10,35:10,70:10,105:10,140:10"] {
            precondition(HapticPattern(rawValue: invalid) == nil)
        }
        settings.set("rhythm/90/85,45", forKey: ExplorerRhythm.savedKey)
        NotificationSource.question.assign(.rhythm(first), in: settings)
        let snapshot = NotificationSource.question.pattern(in: settings)
        settings.set(second.encoded, forKey: ExplorerRhythm.savedKey)
        precondition(snapshot == .rhythm(first) && NotificationSource.question.pattern(in: settings) == edited)
        precondition(NotificationSource.chatGPT.pattern(in: settings) == .ripple)
        print("Explorer bounds, pulse offsets, saved assignment, and queued snapshots passed.")

        var played: [HapticPattern] = []
        let queue = TapQueue(arrivalSpacing: .milliseconds(5), touchSpacing: .milliseconds(5)) { pattern, _ in
            played.append(pattern)
            return true
        }
        func waitForCount(_ count: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(1)
            while played.count < count && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
            precondition(played.count == count)
        }
        queue.enqueue(2, pattern: NotificationSource.zulip.pattern(in: settings))
        queue.enqueue(pattern: NotificationSource.chatGPT.pattern(in: settings))
        try await waitForCount(3)
        precondition(played == [.ripple, .heartbeat, .heartbeat])
        NotificationSource.zulip.assign(.knock, in: settings)
        queue.contact(true)
        try await waitForCount(4)
        queue.enqueue(pattern: NotificationSource.zulip.pattern(in: settings))
        try await waitForCount(7)
        precondition(Array(played.dropFirst(3)) == [.ripple, .knock, .heartbeat, .heartbeat])
        precondition(queue.waitingForTouch == 0 && queue.pending == 0)
        var order: [HapticPattern] = []
        var release: CheckedContinuation<Bool, Never>?
        let previews = TapQueue(arrivalSpacing: .zero, touchSpacing: .zero) { pattern, _ in
            precondition(release == nil)
            order.append(pattern)
            return await withCheckedContinuation { release = $0 }
        }
        func awaitPlayback(_ count: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(1)
            while order.count < count && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
            precondition(order.count == count && release != nil)
        }
        func finishPlayback() {
            let reply = release!
            release = nil
            reply.resume(returning: true)
        }
        previews.preview(.echo)
        try await awaitPlayback(1)
        precondition(previews.waitingForTouch == 0)
        previews.enqueue(pattern: .softTick)
        previews.preview(.knock)
        previews.preview(.ripple)
        finishPlayback()
        try await awaitPlayback(2)
        finishPlayback()
        try await awaitPlayback(3)
        finishPlayback()
        try await Task.sleep(for: .milliseconds(10))
        precondition(order == [.echo, .ripple, .softTick])
        precondition(previews.waitingForTouch == 1 && previews.pending == 0)
        var colorsPlayed: [TapColor] = []
        let colored = TapQueue(arrivalSpacing: .zero, touchSpacing: .zero) { _, color in
            colorsPlayed.append(color)
            return true
        }
        colored.enqueue(pattern: .doubleTap, color: .blue, request: "question")
        colored.enqueue(pattern: .knock, color: .amber)
        func waitForColors(_ count: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(1)
            while colorsPlayed.count < count && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(1))
            }
            precondition(colorsPlayed.count == count)
        }
        try await waitForColors(2)
        precondition(colored.waitingColor == .amber)
        colored.resolve("question")
        colored.contact(true)
        try await waitForColors(3)
        precondition(colorsPlayed == [.amber, .blue, .amber])
        precondition(colored.waitingForTouch == 0)
        print("One-shot previews, rapid switching, and notification playback passed.")
        print("Source defaults, persistence, mixed-source queue and replayed assignments passed.")
    }
}
