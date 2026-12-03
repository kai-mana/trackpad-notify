import Foundation
import IOKit

// Run in a short-lived helper so a change to the private ABI cannot crash the menu bar app.
enum TapError: String, Error {
    case missingTrackpad, unsupportedInterface, driverRejected, unknownPattern, invalidVolume
}

func builtInTrackpadID() throws -> UInt64 {
    var deviceID: UInt64?
    for driver in ["AppleMultitouchTrackpadHIDEventDriver", "AppleMultitouchTrackpad"] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(driver), &iterator) == KERN_SUCCESS else { continue }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> NSNumber? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
            }
            if property("Built-In")?.boolValue == true, let id = property("mt-device-id")?.uint64Value, id != 0 {
                deviceID = id
                break
            }
        }
        if deviceID != nil { break }
    }
    guard let deviceID else { throw TapError.missingTrackpad }
    return deviceID
}

private func envelopedSine(hz: Int, widthMS: Double, strength: Double) -> [[String: Any]] {
    // Five nested sine bursts approximate a bell: each adds only the difference
    // from the previous level, then drops out in reverse order after the peak.
    let count = 5
    let periodMS = 1000 / Double(hz)
    let layerSpacing = widthMS / Double(2 * count)
    let phaseOrigin = 2 * layerSpacing
    var previousLevel = 0.0
    return (0..<count).map { layer in
        let nominalStart = Double(layer) * layerSpacing
        // Keep overlapping oscillators near the same phase so they reinforce one another.
        let alignedStart = phaseOrigin + ((nominalStart - phaseOrigin) / periodMS).rounded() * periodMS
        let tolerance = periodMS / 8
        let nearPhase = min(alignedStart + tolerance, max(alignedStart - tolerance, nominalStart))
        let start = layer == 0 ? 0 : min(Double(count - 1) * layerSpacing, max(0, nearPhase))
        let position = (Double(layer) + 0.5) / Double(count) - 1
        let level = layer == count - 1 ? 1 : ExplorerRhythm.envelope(at: position)
        let amplitude = (level - previousLevel) * strength
        previousLevel = level
        return ["Type": "Sine", "FrequencykHz": Double(hz) / 1000, "Amplitude": amplitude,
                "DelayMS": start, "DurationMS": widthMS - 2 * start]
    }
}

func playTap(_ pattern: HapticPattern, percent: Double, signalAcceptance: Bool) throws {
    guard percent.isFinite, (0...100).contains(percent) else { throw TapError.invalidVolume }
    guard percent > 0 else { return } // Zero is a default-strength sentinel in the private API.
    let gain = percent / 100
    let deviceID = try builtInTrackpadID()
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let lib = dlopen(path, RTLD_LOCAL | RTLD_NOW) else { throw TapError.unsupportedInterface }
    defer { dlclose(lib) }
    func symbol<T>(_ name: String, _: T.Type) throws -> T {
        guard let pointer = dlsym(lib, name) else { throw TapError.unsupportedInterface }
        return unsafeBitCast(pointer, to: T.self)
    }
    typealias Handle = UnsafeRawPointer
    let create = try symbol("MTActuatorCreateFromDeviceID", (@convention(c) (UInt64) -> Handle?).self)
    let open = try symbol("MTActuatorOpen", (@convention(c) (Handle, UInt32) -> IOReturn).self)
    let close = try symbol("MTActuatorClose", (@convention(c) (Handle) -> IOReturn).self)
    guard let handle = create(deviceID) else { throw TapError.missingTrackpad }
    defer { Unmanaged<AnyObject>.fromOpaque(handle).release() }
    guard open(handle, 0) == kIOReturnSuccess else { throw TapError.driverRejected }
    func accepted(_ result: IOReturn) throws {
        guard result == kIOReturnSuccess else { throw TapError.driverRejected }
        if signalAcceptance {
            var accepted: UInt8 = 1
            _ = write(STDOUT_FILENO, &accepted, 1)
        }
    }
    do {
        if pattern == .mediumTap {
            let actuate = try symbol("MTActuatorActuate", (@convention(c) (Handle, Int32, UInt32, Float, Float) -> IOReturn).self)
            try accepted(actuate(handle, 5, 0, Float(gain), 1))
        } else {
            let createPulse = try symbol("MTActuationCreateFromDictionary", (@convention(c) (CFDictionary, Int32) -> Handle?).self)
            let actuate = try symbol("MTActuationActuate", (@convention(c) (Handle, Handle, UInt32, Float, Float) -> IOReturn).self)
            let toneHz: Int?
            if case .rhythm(let rhythm) = pattern { toneHz = rhythm.toneHz } else { toneHz = nil }
            let start = ProcessInfo.processInfo.systemUptime
            func wait(until offset: TimeInterval) {
                let delay = start + offset - ProcessInfo.processInfo.systemUptime
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            }
            for pulse in pattern.pulses {
                let amplitude = pulse.amplitude * gain
                var shape: [String: Any] = [
                    "BaseWaveform": ["Type": "Gaussian", "Amplitude": amplitude, "DurationMS": pulse.widthMilliseconds],
                    "Tones": []
                ]
                if let hz = toneHz {
                    shape["BaseWaveform"] = ["Type": "Gaussian", "Amplitude": 0.0, "DurationMS": pulse.widthMilliseconds]
                    // Revision 10's factory tone-only profiles use a normalized peak of 0.33.
                    shape["Tones"] = envelopedSine(hz: hz, widthMS: pulse.widthMilliseconds,
                                                   strength: 0.33 * amplitude / 36)
                }
                guard let waveform = createPulse(shape as CFDictionary, 0) else { throw TapError.driverRejected }
                defer { Unmanaged<AnyObject>.fromOpaque(waveform).release() }
                let onset = pulse.position * pattern.profileDuration
                wait(until: onset)
                try accepted(actuate(waveform, handle, 0, toneHz == nil ? 0 : 1, 0))
            }
            wait(until: pattern.profileDuration)
        }
    } catch {
        _ = close(handle)
        throw error
    }
    guard close(handle) == kIOReturnSuccess else { throw TapError.driverRejected }
}

@main
enum HapticHelper {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            if args == ["--watch-contact"] {
                try watchContact()
            } else if args.isEmpty || args == ["--signal-tap"] {
                try playTap(.mediumTap, percent: 100, signalAcceptance: !args.isEmpty)
            } else if (2...3).contains(args.count), args[0] == "--signal-tap", let pattern = HapticPattern(rawValue: args[1]) {
                let defaultPercent = pattern == .mediumTap ? 100 : HapticVolume.defaultPercent
                guard let percent = args.count == 3 ? Double(args[2]) : defaultPercent else { throw TapError.invalidVolume }
                try playTap(pattern, percent: percent, signalAcceptance: true)
            } else { throw TapError.unknownPattern }
        }
        catch {
            FileHandle.standardError.write(Data("Trackpad tap unavailable: \(error)\n".utf8))
            exit(1)
        }
    }
}
