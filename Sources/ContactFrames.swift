import Foundation

// Emit just contact edges. Keeping the held state across gaps avoids mistaking
// a stationary finger or a second finger for a new touch.
struct ContactFrames {
    private var touching: Bool?
    mutating func update(count: Int32, bytes: UnsafeRawPointer?, timestamp: Double) -> UInt8? {
        guard (0...16).contains(count), timestamp.isFinite else { return nil }
        var active = false
        var landing = false
        for index in 0..<Int(count) {
            guard let bytes else { return nil }
            let record = bytes.advanced(by: index * 96)
            let time = record.loadUnaligned(fromByteOffset: 8, as: Double.self)
            let phase = record.loadUnaligned(fromByteOffset: 20, as: Int32.self)
            guard time.isFinite, abs(time - timestamp) < 1, (0...7).contains(phase) else { return nil }
            active = active || phase == 3 || phase == 4
            landing = landing || phase == 3
        }
        defer { touching = active }
        guard active != touching else { return nil }
        // A finger already resting at startup establishes a baseline.
        if active && touching == nil && !landing { return 2 }
        return active ? 1 : 0
    }
}
