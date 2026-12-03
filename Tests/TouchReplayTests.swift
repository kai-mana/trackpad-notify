import Foundation

@main @MainActor
enum TouchReplayTests {
    static func main() async throws {
        var frames = ContactFrames()
        func frame(_ phases: [Int32]) -> UInt8? {
            var records = Data(count: phases.count * 96)
            return records.withUnsafeMutableBytes { bytes in
                for (i, phase) in phases.enumerated() {
                    bytes.storeBytes(of: 10.0, toByteOffset: i * 96 + 8, as: Double.self)
                    bytes.storeBytes(of: phase, toByteOffset: i * 96 + 20, as: Int32.self)
                }
                return frames.update(count: Int32(phases.count), bytes: bytes.baseAddress, timestamp: 10)
            }
        }
        precondition(frame([4]) == 2) // A held finger when the listener attaches.
        precondition(frame([4, 3]) == nil)
        precondition(frame([5, 4]) == nil)
        precondition(frame([]) == 0)
        precondition(frame([3]) == 1)
        precondition(frame([99]) == nil)
        precondition(frame([4]) == nil)
        precondition(frame([5]) == 0)

        let clock = ContinuousClock()
        let spacing = Duration.milliseconds(30)
        var starts: [ContinuousClock.Instant] = []
        var finish: CheckedContinuation<Bool, Never>?
        let taps = TapQueue(arrivalSpacing: spacing, touchSpacing: spacing) { _, _, _ in
            starts.append(clock.now)
            return await withCheckedContinuation { finish = $0 }
        }
        var waitingCounts: [Int] = []
        taps.onWaitingChanged = { waitingCounts.append($0) }
        func complete(_ ok: Bool = true) {
            let reply = finish!
            finish = nil
            reply.resume(returning: ok)
        }
        func awaitStart(_ n: Int) async throws {
            let deadline = clock.now + .seconds(2)
            while starts.count < n && clock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
            precondition(starts.count == n && finish != nil)
        }

        taps.enqueue(3)
        for n in 1...3 { try await awaitStart(n); complete() }
        try await Task.sleep(for: spacing * 2)
        precondition(starts.count == 3 && taps.waitingForTouch == 3)

        taps.contact(false)
        taps.contact(true)
        try await awaitStart(4)
        complete()
        // A stationary finger emits no more contact edges. The timer must drive replay #2.
        try await awaitStart(5)
        precondition(taps.waitingForTouch == 1)
        taps.contact(false) // Release during playback does not cancel or advance it.
        complete()
        taps.contact(true)
        taps.contact(false) // This gesture ends before spacing permits another start.
        try await Task.sleep(for: spacing * 2)
        precondition(starts.count == 5 && taps.waitingForTouch == 1)

        taps.contact(true)
        try await awaitStart(6)
        complete(false)
        try await Task.sleep(for: spacing * 2)
        precondition(taps.failed && taps.waitingForTouch == 1)
        taps.retry()
        taps.suspended = true
        taps.suspended = false
        taps.contact(true, baseline: true)
        try await Task.sleep(for: spacing * 2)
        precondition(starts.count == 6)
        taps.contact(false)
        taps.contact(true)
        try await awaitStart(7)
        complete()
        try await Task.sleep(for: spacing * 2)
        precondition(taps.pending == 0 && taps.waitingForTouch == 0)
        precondition(waitingCounts == [3, 2, 1, 0, 1, 0], "Badge count must follow the queue across a failed replay")
        for index in 1..<starts.count { precondition(starts[index] - starts[index - 1] >= spacing) }
        print("Immediate delivery, continuous replay during a hold, lift during playback, spacing, baseline and retry passed.")
    }
}
