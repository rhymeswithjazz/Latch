import AppKit
import CoreGraphics
import Darwin
import UnlockerCore

public enum ScreenLockError: Error { case unavailable }

@MainActor
public final class ScreenLock: DepartureActing {
    private typealias LockFunction = @convention(c) () -> Void
    private let handle: UnsafeMutableRawPointer?
    private let function: LockFunction?
    public var isAvailable: Bool { function != nil }

    public init() {
        handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY | RTLD_LOCAL)
        if let handle, let symbol = dlsym(handle, "SACLockScreenImmediate") {
            function = unsafeBitCast(symbol, to: LockFunction.self)
        } else { function = nil }
    }

    public func perform() async throws {
        guard let function else { throw ScreenLockError.unavailable }
        function()
    }
}

@MainActor
public final class SessionMonitor: SessionReading {
    private var sleeping = false
    private var inactive = false
    private var screenSaverRunning = false
    public var onChange: ((SessionState) -> Void)?
    private var observers: [NSObjectProtocol] = []

    public init() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let name = notification.name
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch name {
                    case NSWorkspace.willSleepNotification: self.sleeping = true
                    case NSWorkspace.didWakeNotification: self.sleeping = false
                    case NSWorkspace.sessionDidResignActiveNotification: self.inactive = true
                    case NSWorkspace.sessionDidBecomeActiveNotification: self.inactive = false
                    default: break
                    }
                    self.onChange?(self.current())
                }
            })
        }
        // Screen saver notifications are also undocumented macOS behavior.
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screensaver.didstart", "com.apple.screensaver.didstop"] {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] notification in
                let name = notification.name.rawValue
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if name == "com.apple.screensaver.didstart" { self.screenSaverRunning = true }
                    if name == "com.apple.screensaver.didstop" || name == "com.apple.screenIsUnlocked" {
                        self.screenSaverRunning = false
                    }
                    // A password requirement can make current() report locked before didstart arrives.
                    self.onChange?(name == "com.apple.screensaver.didstart" ? .screenSaver : self.current())
                }
            })
        }
    }

    public var secondsSinceInput: TimeInterval {
        // kCGAnyInputEventType, which Swift does not import.
        guard let anyInput = CGEventType(rawValue: ~0) else { return .infinity }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
    }

    public func current() -> SessionState {
        if sleeping { return .asleep }
        if inactive { return .inactive }
        return Self.decode(CGSessionCopyCurrentDictionary() as? [String: Any], screenSaverRunning: screenSaverRunning)
    }

    public static func decode(_ dictionary: [String: Any]?, screenSaverRunning: Bool = false) -> SessionState {
        guard let dictionary else { return .unknown }
        // This lock key and the distributed notifications are undocumented macOS behavior.
        if dictionary["CGSSessionScreenIsLocked"] as? Bool == true { return .locked }
        guard dictionary[kCGSessionOnConsoleKey as String] as? Bool == true else { return .inactive }
        guard dictionary[kCGSessionLoginDoneKey as String] as? Bool == true else { return .unknown }
        if screenSaverRunning { return .screenSaver }
        return .unlocked
    }
}
