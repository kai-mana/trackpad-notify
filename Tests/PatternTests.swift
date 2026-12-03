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
        second.spacingMS = 150
        second.strengths[3] = 100
        precondition(second.strengths == [85, 45, 45, 100])
        precondition(HapticPattern(rawValue: second.encoded) == .rhythm(second))
        let edited = HapticPattern.rhythm(second)
        precondition(edited.pulses.count == 4 && edited.pulses.last?.amplitude == 36)
        precondition(abs(edited.pulses[3].position * edited.profileDuration - 0.45) < 0.000001)
        for invalid in ["rhythm/0/90", "rhythm/999/30", "rhythm/90/0", "rhythm/90/101",
                        "rhythm/90/", "rhythm/90/55,,45", "rhythm/90/10,10,10,10,10"] {
            precondition(HapticPattern(rawValue: invalid) == nil)
        }
        settings.set(first.encoded, forKey: ExplorerRhythm.savedKey)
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
