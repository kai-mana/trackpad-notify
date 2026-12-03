import Foundation
import OSLog

@MainActor
final class ContactMonitor {
    private var lifetime: Pipe?
    private var generation = 0
    private var retryAfter = 0.0
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TrackpadNotify", category: "contact")

    func start(onEdge: @escaping (UInt8) -> Void) {
        guard lifetime == nil, ProcessInfo.processInfo.systemUptime >= retryAfter else { return }
        let input = Pipe()
        let output = Pipe()
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/TrackpadTap")
        process.arguments = ["--watch-contact"]
        process.standardInput = input
        process.standardOutput = output
        do { try process.run() }
        catch {
            retryAfter = ProcessInfo.processInfo.systemUptime + 30
            log.error("Could not start the trackpad contact listener")
            return
        }
        lifetime = input
        generation += 1
        let current = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let reader = output.fileHandleForReading
            while true {
                let data = reader.availableData
                if data.isEmpty { break }
                DispatchQueue.main.async {
                    guard self.generation == current else { return }
                    for edge in data where edge <= 2 { onEdge(edge) }
                }
            }
            process.waitUntilExit()
            DispatchQueue.main.async {
                guard self.generation == current else { return }
                self.stop()
                onEdge(0)
                self.retryAfter = ProcessInfo.processInfo.systemUptime + 30
                self.log.error("Trackpad contact listener exited")
            }
        }
    }

    func stop() {
        generation += 1
        try? lifetime?.fileHandleForWriting.close()
        lifetime = nil
    }
}
