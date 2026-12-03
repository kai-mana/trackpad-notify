import Foundation

private typealias Callback = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
private let lock = NSLock()
private var frames = ContactFrames()
private let receive: Callback = { _, bytes, count, timestamp, _ in
    lock.withLock {
        if var edge = frames.update(count: count, bytes: bytes, timestamp: timestamp) {
            _ = write(STDOUT_FILENO, &edge, 1)
        }
    }
    return 0
}

func watchContact() throws {
    let id = try builtInTrackpadID()
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let library = dlopen(path, RTLD_LOCAL | RTLD_NOW) else { throw TapError.unsupportedInterface }
    defer { dlclose(library) }
    func symbol<T>(_ name: String, _: T.Type) throws -> T {
        guard let ptr = dlsym(library, name) else { throw TapError.unsupportedInterface }
        return unsafeBitCast(ptr, to: T.self)
    }
    typealias Device = UnsafeRawPointer
    typealias Register = @convention(c) (Device, Callback) -> Void
    typealias End = @convention(c) (Device) -> Void
    let create = try symbol("MTDeviceCreateFromDeviceID", (@convention(c) (UInt64) -> Device?).self)
    let register = try symbol("MTRegisterContactFrameCallback", Register.self)
    let unregister = try symbol("MTUnregisterContactFrameCallback", Register.self)
    let start = try symbol("MTDeviceStart", (@convention(c) (Device, Int32) -> Void).self)
    let stop = try symbol("MTDeviceStop", End.self)
    let release = try symbol("MTDeviceRelease", End.self)
    guard let device = create(id) else { throw TapError.missingTrackpad }
    defer { release(device) }
    register(device, receive)
    start(device, 0)
    defer { unregister(device, receive); stop(device) }
    // The parent owns the write end. Quit and clean up on sleep, app exit or crash.
    let runLoop = CFRunLoopGetCurrent()!
    let port = Port()
    RunLoop.current.add(port, forMode: .default)
    defer { port.invalidate() }
    DispatchQueue.global().async {
        _ = FileHandle.standardInput.readDataToEndOfFile()
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(runLoop) }
        CFRunLoopWakeUp(runLoop)
    }
    CFRunLoopRun()
}
