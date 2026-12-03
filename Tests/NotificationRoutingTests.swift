import Foundation

@main @MainActor
enum NotificationRoutingTests {
    static func main() async throws {
        let clock = ContinuousClock()
        let spacing = Duration.milliseconds(30)
        var completion: CheckedContinuation<Bool, Never>?
        let taps = TapQueue(arrivalSpacing: spacing, touchSpacing: spacing) { _, _, _ in
            precondition(completion == nil)
            return await withCheckedContinuation { completion = $0 }
        }

        func expectStart(_ id: Int) async throws {
            let timeout = clock.now + .seconds(2)
            while completion == nil && clock.now < timeout { try await Task.sleep(for: .milliseconds(1)) }
            precondition(completion != nil && taps.playingID == id, "Expected notification \(id)")
        }
        func finish(_ success: Bool = true) {
            let reply = completion!
            completion = nil
            reply.resume(returning: success)
        }
        func expectIdle() async throws {
            try await Task.sleep(for: spacing * 2)
            precondition(completion == nil && taps.playingID == nil)
        }

        // Off-pad arrivals are newest-first, without interrupting the active alert.
        taps.enqueue(2)
        try await expectStart(2)
        taps.enqueue()
        precondition(taps.playingID == 2)
        finish()
        try await expectStart(3)
        finish()
        try await expectStart(1)
        finish()
        try await expectIdle()

        taps.contact(true)
        try await expectStart(3) // Completion order was 2, 3, 1. Arrival order wins.
        taps.enqueue(2)         // 4 and 5 arrived during contact.
        precondition(taps.pending == 0)
        finish()
        try await expectStart(5)
        finish()
        try await expectStart(4)
        finish()
        // The original hold continues through the remaining off-pad replays.
        try await expectStart(2)
        taps.enqueue()
        taps.contact(false) // 6 lost contact before it could play.
        finish()
        try await expectIdle()
        precondition(taps.pending == 0 && taps.waitingForTouch == 2)
        taps.contact(true)
        try await expectStart(6)
        finish(false)
        taps.retry()
        try await expectIdle()
        taps.contact(false)
        taps.contact(true)
        taps.retry()
        try await expectStart(6)
        finish()
        try await expectStart(1)
        finish()
        try await expectIdle()
        precondition(taps.pending == 0 && taps.waitingForTouch == 0)

        // An already-held finger on listener startup also routes a new alert directly.
        taps.contact(false)
        taps.contact(true, baseline: true)
        taps.enqueue()
        try await expectStart(7)
        finish()
        try await expectIdle()
        precondition(taps.pending == 0 && taps.waitingForTouch == 0)
        print("Newest-first order, single delivery during contact, lift before playback, and retry passed.")
    }
}
