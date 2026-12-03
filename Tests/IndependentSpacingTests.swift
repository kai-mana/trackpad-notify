import Foundation

@main @MainActor
enum IndependentSpacingTests {
    static func main() async throws {
        let clock = ContinuousClock()
        let arrivalSpacing = Duration.milliseconds(1500)
        let touchSpacing = Duration.milliseconds(200)
        var starts: [ContinuousClock.Instant] = []
        var finish: CheckedContinuation<Bool, Never>?
        let taps = TapQueue() { _, _, _ in
            precondition(finish == nil, "Actuator commands overlapped")
            starts.append(clock.now)
            return await withCheckedContinuation { finish = $0 }
        }
        func awaitStart(_ index: Int) async throws {
            let deadline = clock.now + .seconds(2)
            while starts.count < index && clock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
            precondition(starts.count == index && finish != nil)
        }
        func complete() {
            let reply = finish!
            finish = nil
            reply.resume(returning: true)
        }

        taps.enqueue(2)
        try await awaitStart(1)
        complete()
        try await Task.sleep(for: .milliseconds(30)) // Arrival #2 is waiting for its own spacing.
        taps.contact(true)
        try await awaitStart(2)
        precondition(starts[1] - starts[0] < arrivalSpacing && taps.waitingForTouch == 1)
        // Hold this replay until the instant queue is ready. It must wait for the actuator.
        try await Task.sleep(for: arrivalSpacing)
        precondition(starts.count == 2)
        complete()
        let replayFinished = clock.now
        try await awaitStart(3)
        precondition(starts[2] - replayFinished < arrivalSpacing && starts[2] - starts[0] >= arrivalSpacing)
        taps.contact(false)
        taps.contact(true)
        complete()
        try await awaitStart(4)
        precondition(starts[3] - replayFinished >= touchSpacing && starts[3] - replayFinished < arrivalSpacing && taps.waitingForTouch == 0)
        complete()
        print("Independent arrival and replay deadlines, queue wake-up, and exclusive actuator access passed.")
    }
}
