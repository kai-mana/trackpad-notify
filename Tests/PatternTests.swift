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
        NotificationSource.zulip.setVolumeOverride(32, in: settings)
        NotificationSource.question.setVolumeOverride(0, in: settings)
        precondition(NotificationSource.zulip.volumeOverride(in: reloaded) == 32)
        precondition(NotificationSource.question.volumeOverride(in: reloaded) == 0)
        precondition(NotificationSource.chatGPT.volumeOverride(in: reloaded) == nil)
        precondition(HapticVolume.percent(in: reloaded) == 100)
        NotificationSource.question.setVolumeOverride(nil, in: settings)
        precondition(NotificationSource.question.volumeOverride(in: reloaded) == nil)

        for preset in HapticPattern.presets {
            precondition(HapticPattern(rawValue: preset.rawValue) == preset)
        }
        let first = ExplorerRhythm()
        var second = first
        precondition(second.addTap(timeMS: 450, strength: 100) == 2)
        precondition(second.addTap(timeMS: 180, strength: 45) == 2)
        second.move(1, timeMS: 120, strength: 39)
        second.move(0, timeMS: 20, strength: 85)
        precondition(second.taps.map(\.timeMS) == [20, 120, 180, 450])
        precondition(second.taps.map(\.strength) == [85, 39, 45, 100])
        let legacy = ExplorerRhythm(encoded: "rhythm/145/85,39,78,45")!
        precondition(legacy.taps.map(\.timeMS) == [0, 145, 290, 435])
        precondition(ExplorerRhythm(encoded: legacy.encoded) == legacy)
        precondition(first.toneHz == nil && legacy.toneHz == nil)
        precondition(ExplorerRhythm(encoded: second.encoded)?.toneHz == nil)
        var varied = second
        varied.setWidth(4.5, for: 0)
        varied.setWidth(10.5, for: 3)
        varied.move(0, timeMS: 21, strength: 81)
        precondition(varied.taps[0].peakTimeMS == 23.25 && varied.durationMS == 460.5)
        precondition(first.taps.allSatisfy { $0.widthMS == 6 } && legacy.taps.allSatisfy { $0.widthMS == 6 })
        for hz in [nil, 1200] as [Int?] {
            varied.toneHz = hz
            precondition(ExplorerRhythm(encoded: varied.encoded) == varied)
            let pattern = HapticPattern.rhythm(varied)
            precondition(pattern.pulses.map(\.widthMilliseconds) == [4.5, 6, 6, 10.5])
        }
        let durationWithoutTone = second.durationMS
        for hz in [100, 300, 600, 1200, 2400] {
            second.toneHz = hz
            precondition(HapticPattern(rawValue: second.encoded) == .rhythm(second))
            precondition(second.durationMS == durationWithoutTone)
        }
        var bounded = second
        bounded.move(1, timeMS: 400, strength: 150)
        precondition(bounded.taps[1] == .init(timeMS: 145, strength: 100))
        bounded.move(1, timeMS: 0, strength: 0)
        precondition(bounded.taps[1] == .init(timeMS: 55, strength: 10))
        var dense = ExplorerRhythm(encoded: "rhythm2/660:40")!
        for _ in 0..<7 {
            let time = dense.suggestedTapTimeMS!
            precondition(dense.addTap(timeMS: time, strength: 100) != nil)
        }
        precondition(dense.taps.count == 8 && dense.taps.last?.timeMS == 660)
        precondition(ExplorerRhythm(encoded: dense.encoded) == dense)
        precondition(dense.addTap(timeMS: 659, strength: 65) == nil)
        let snapshotBeforeRemove = dense.taps
        dense.removeTap(at: 3)
        precondition(dense.taps == Array(snapshotBeforeRemove.prefix(3)) + snapshotBeforeRemove.dropFirst(4))
        while dense.taps.count > 1 { dense.removeTap(at: 0) }
        dense.removeTap(at: 0)
        precondition(dense.taps.count == 1)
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
                        "rhythm3/99/0:85", "rhythm3/2401/0:85", "rhythm3//0:85", "rhythm3/300/0:85,1:50",
                        "rhythm4/0/0:85", "rhythm4/0/0:85:0.5", "rhythm4/0/0:85:11", "rhythm4/0/0:85:4.25",
                        "rhythm4/0/0:85:nan", "rhythm4/99/0:85:4"] {
            precondition(HapticPattern(rawValue: invalid) == nil)
        }
        settings.set("rhythm/90/85,45", forKey: ExplorerRhythm.savedKey)
        NotificationSource.question.assign(.rhythm(first), in: settings)
        let snapshot = NotificationSource.question.pattern(in: settings)
        settings.set(second.encoded, forKey: ExplorerRhythm.savedKey)
        precondition(snapshot == .rhythm(first) && NotificationSource.question.pattern(in: settings) == edited)
        precondition(NotificationSource.chatGPT.pattern(in: settings) == .ripple)
        var toneDeliveries: [HapticPattern] = []
        let toneQueue = TapQueue(arrivalSpacing: .zero, touchSpacing: .zero) { pattern, _, _ in
            toneDeliveries.append(pattern)
            return true
        }
        toneQueue.enqueue(pattern: edited)
        second.toneHz = nil
        let deadline = ContinuousClock.now + .seconds(1)
        while toneDeliveries.isEmpty && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        toneQueue.contact(true)
        while toneDeliveries.count < 2 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        precondition(toneDeliveries == [edited, edited] && edited != .rhythm(second))
        print("Explorer bounds, pulse offsets, saved assignment, and queued snapshots passed.")

        var played: [HapticPattern] = []
        let queue = TapQueue(arrivalSpacing: .milliseconds(5), touchSpacing: .milliseconds(5)) { pattern, _, _ in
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
        var previewVolumes: [Double?] = []
        var release: CheckedContinuation<Bool, Never>?
        let previews = TapQueue(arrivalSpacing: .zero, touchSpacing: .zero) { pattern, _, volume in
            precondition(release == nil)
            order.append(pattern)
            previewVolumes.append(volume)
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
        previews.preview(.echo, volumePercent: 43)
        try await awaitPlayback(1)
        precondition(previews.waitingForTouch == 0)
        previews.enqueue(pattern: .softTick)
        previews.preview(.knock, volumePercent: 51)
        previews.preview(.ripple, volumePercent: 0)
        finishPlayback()
        try await awaitPlayback(2)
        finishPlayback()
        try await awaitPlayback(3)
        finishPlayback()
        try await Task.sleep(for: .milliseconds(10))
        precondition(order == [.echo, .ripple, .softTick])
        precondition(previewVolumes == [43, 0, nil])
        precondition(previews.waitingForTouch == 1 && previews.pending == 0)
        var colorsPlayed: [TapColor] = []
        var queuedVolumes: [Double?] = []
        let colored = TapQueue(arrivalSpacing: .zero, touchSpacing: .zero) { _, color, volume in
            colorsPlayed.append(color)
            queuedVolumes.append(volume)
            return true
        }
        colored.enqueue(pattern: .doubleTap, color: .blue, request: "question")
        colored.enqueue(pattern: .knock, color: .amber, volumePercent: 33)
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
        precondition(queuedVolumes == [33, nil, 33])
        precondition(colored.waitingForTouch == 0)
        print("One-shot previews, rapid switching, and notification playback passed.")
        print("Source defaults, persistence, mixed-source queue and replayed assignments passed.")
    }
}
