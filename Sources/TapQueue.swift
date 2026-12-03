import Foundation

@MainActor
final class TapQueue {
    var onPreviewChanged: ((HapticPattern?, Bool) -> Void)?
    private var nextPreview: Playback?
    private var previewInProgress = false
    var onWaitingChanged: ((Int) -> Void)?
    private struct Playback {
        let pattern: HapticPattern
        let color: TapColor
        let volumePercent: Double?
    }
    private struct Entry {
        let id: Int
        let playback: Playback
        let request: String?
    }

    var waitingColor: TapColor? {
        [arrivals.last, touchQueue.last].compactMap { $0 }.max { $0.id < $1.id }?.playback.color
    }
    private let play: (HapticPattern, TapColor, Double?) async -> Bool
    private let arrivalSpacing: Duration
    private let touchSpacing: Duration
    private let clock = ContinuousClock()
    private var arrivalReadyAt = ContinuousClock.now
    private var replayReadyAt = ContinuousClock.now
    private var wakeUp: Task<Void, Never>?
    // IDs preserve original arrival order when a completed instant tap becomes
    // eligible for replay. The newest playable item is at the end of each stack.
    private var lastID = 0
    private var arrivals: [Entry] = []
    private var touchQueue: [Entry] = []
    private var playingRequest: String?
    private var resolvedWhilePlaying = false
    private(set) var playingID: Int?
    var pending: Int { arrivals.count }
    var waitingForTouch: Int { pending + touchQueue.count }
    // nil when lifted. A fresh touch can play the entire backlog; a baseline
    // from listener startup only qualifies arrivals observed since it attached.
    private var minimumTouchID: Int?
    private var failedRequest: String?
    private(set) var failed = false
    var suspended = false {
        didSet {
            if suspended { nextPreview = nil; contact(false) }
            startIfReady()
        }
    }

    init(arrivalSpacing: Duration = .milliseconds(1500), touchSpacing: Duration = .milliseconds(200),
         play: @escaping (HapticPattern, TapColor, Double?) async -> Bool) {
        self.arrivalSpacing = arrivalSpacing
        self.touchSpacing = touchSpacing
        self.play = play
    }

    func preview(_ pattern: HapticPattern, color: TapColor = .red, volumePercent: Double? = nil) {
        guard !suspended else { return }
        nextPreview = Playback(pattern: pattern, color: color, volumePercent: volumePercent)
        startIfReady()
    }

    func enqueue(_ count: Int = 1, pattern: HapticPattern = .mediumTap, color: TapColor = .red,
                 volumePercent: Double? = nil, request: String? = nil) {
        guard count > 0 else { return }
        let ids = (lastID + 1)...(lastID + count)
        lastID = ids.upperBound
        let playback = Playback(pattern: pattern, color: color, volumePercent: volumePercent)
        let entries = ids.map { Entry(id: $0, playback: playback, request: request) }
        if minimumTouchID != nil {
            touchQueue.append(contentsOf: entries)
        } else {
            arrivals.append(contentsOf: entries)
        }
        onWaitingChanged?(waitingForTouch)
        startIfReady()
    }

    func resolve(_ request: String) {
        if playingRequest == request { resolvedWhilePlaying = true }
        if failedRequest == request {
            failedRequest = nil
            failed = false
        }
        arrivals.removeAll { $0.request == request }
        touchQueue.removeAll { $0.request == request }
        onWaitingChanged?(waitingForTouch)
        startIfReady()
    }

    func contact(_ down: Bool, baseline: Bool = false) {
        guard down != (minimumTouchID != nil) else { return }
        if down && !suspended {
            minimumTouchID = baseline ? lastID + 1 : 0
        } else {
            minimumTouchID = nil
        }
        startIfReady()
    }

    func retry() {
        failedRequest = nil
        failed = false
        startIfReady()
    }

    private var canReplay: Bool {
        guard let minimumTouchID, let newest = touchQueue.last else { return false }
        return newest.id >= minimumTouchID
    }

    private func insertForTouch(_ entry: Entry) {
        let index = touchQueue.lastIndex(where: { $0.id < entry.id }).map { $0 + 1 } ?? 0
        touchQueue.insert(entry, at: index)
    }

    private func startIfReady() {
        guard playingID == nil, !previewInProgress else { return }
        wakeUp?.cancel()
        wakeUp = nil
        guard !suspended else { return }
        if let preview = nextPreview {
            let pattern = preview.pattern
            nextPreview = nil
            previewInProgress = true
            onPreviewChanged?(pattern, false)
            Task {
                let success = await play(pattern, preview.color, preview.volumePercent)
                previewInProgress = false
                onPreviewChanged?(nil, !success)
                startIfReady()
            }
            return
        }
        guard !failed else { return }

        let deadlines = [pending > 0 ? arrivalReadyAt : nil, canReplay ? replayReadyAt : nil]
        guard let first = deadlines.compactMap({ $0 }).min() else { return }
        wakeUp = Task {
            if first > clock.now {
                do { try await clock.sleep(until: first) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            wakeUp = nil
            let replay = canReplay && replayReadyAt <= clock.now
            let arrivalIndex = arrivals.indices.last
            let entry: Entry
            if replay {
                guard let newest = touchQueue.popLast() else { return }
                entry = newest
                onWaitingChanged?(waitingForTouch)
            } else {
                guard let arrivalIndex else { return }
                entry = arrivals[arrivalIndex]
            }

            playingRequest = entry.request
            resolvedWhilePlaying = false
            playingID = entry.id
            let playback = entry.playback
            let success = await play(playback.pattern, playback.color, playback.volumePercent)
            if replay {
                replayReadyAt = clock.now + touchSpacing
                if !success && !resolvedWhilePlaying {
                    insertForTouch(entry)
                    onWaitingChanged?(waitingForTouch)
                    if let minimumTouchID {
                        self.minimumTouchID = max(minimumTouchID, entry.id + 1)
                    }
                }
            } else {
                arrivalReadyAt = clock.now + arrivalSpacing
                if success, let arrivalIndex = arrivals.firstIndex(where: { $0.id == entry.id }) {
                    arrivals.remove(at: arrivalIndex)
                    insertForTouch(entry)
                }
            }
            failed = !success && !resolvedWhilePlaying
            failedRequest = failed ? entry.request : nil
            playingRequest = nil
            playingID = nil
            startIfReady()
        }
    }
}
