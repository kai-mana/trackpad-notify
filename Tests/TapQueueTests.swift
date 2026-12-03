import Foundation

@main @MainActor
enum TapQueueTests {
    static func main() async throws {
        let clock = ContinuousClock()
        let spacing = Duration.milliseconds(30)
        var starts: [ContinuousClock.Instant] = []
        var completion: CheckedContinuation<Bool, Never>?
        let taps = TapQueue(arrivalSpacing: spacing, touchSpacing: spacing) { _, _, _ in
            starts.append(clock.now)
            return await withCheckedContinuation { reply in
                precondition(completion == nil, "Overlapping helpers")
                completion = reply
            }
        }
        func finish(_ success: Bool) {
            let reply = completion!
            completion = nil
            reply.resume(returning: success)
        }
        func awaitStart(_ count: Int) async throws {
            let deadline = clock.now + .seconds(2)
            while starts.count < count && clock.now < deadline {
                try await Task.sleep(for: .milliseconds(1))
            }
            precondition(starts.count == count && completion != nil)
        }
        taps.enqueue(3)
        try await awaitStart(1)
        taps.enqueue(2)
        finish(true)
        try await awaitStart(2)
        taps.suspended = true
        finish(true)
        try await Task.sleep(for: spacing * 2)
        precondition(starts.count == 2 && taps.pending == 3)
        taps.suspended = false
        try await awaitStart(3)
        finish(false)
        try await Task.sleep(for: .milliseconds(10))
        precondition(taps.failed && taps.pending == 3)
        taps.enqueue()
        taps.retry()
        for count in 4...7 {
            try await awaitStart(count)
            finish(true)
        }
        // The next arrival lands while the last pulse's spacing is still in effect.
        await Task.yield()
        taps.enqueue()
        try await awaitStart(8)
        finish(true)
        try await Task.sleep(for: spacing * 2)
        precondition(taps.pending == 0 && starts.count == 8)
        for index in 1..<starts.count { precondition(starts[index] - starts[index - 1] >= spacing) }
        print("Burst, in-flight arrival, minimum spacing, suspend, resume and retry passed.")
    }
}
