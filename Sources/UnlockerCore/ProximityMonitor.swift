import Foundation

public struct MonitorSettings: Codable, Equatable, Sendable {
    public static let fadedSignalDelay: TimeInterval = 8

    public var threshold: Double
    public var weakSignalDelay: TimeInterval
    public var missingSignalDelay: TimeInterval
    public var passive: Bool

    public init(threshold: Double = -75, weakSignalDelay: TimeInterval = 5,
                missingSignalDelay: TimeInterval = 30, passive: Bool = false) {
        self.threshold = threshold
        self.weakSignalDelay = weakSignalDelay
        self.missingSignalDelay = missingSignalDelay
        self.passive = passive
    }

    public var isValid: Bool {
        threshold.isFinite && (-100 ... -20).contains(threshold)
            && weakSignalDelay.isFinite && (1 ... 60).contains(weakSignalDelay)
            && missingSignalDelay.isFinite && (5 ... 300).contains(missingSignalDelay)
    }
}

public enum SessionState: String, Sendable {
    case unlocked, locked, screenSaver, asleep, inactive, unknown
}

public enum LockReason: String, Codable, Sendable {
    case weakSignal, fadedSignal, missingSignal, manual
}

public enum MonitorState: Equatable, Sendable {
    case waitingForNearby, armed, weakSignal, paused, suspended, verifyingLock
    case proposedLock(LockReason)
    case fault(String)
}

public enum MonitorEffect: Equatable, Sendable {
    case proposeLock(LockReason)
    case requestLock(LockReason)
    case lockConfirmed
    case lockFailed
}

public struct ProximityMonitor: Sendable {
    public private(set) var state: MonitorState = .waitingForNearby
    public private(set) var smoothedRSSI: Double?
    public private(set) var lastSampleTime: TimeInterval?
    public private(set) var lastSampleGap: TimeInterval?
    public private(set) var session: SessionState = .unknown
    public private(set) var settings: MonitorSettings
    public private(set) var diagnosticOnly: Bool
    public private(set) var departureAction: DepartureAction = .lockScreen
    private var samples: [(time: TimeInterval, rssi: Double)] = []
    private var armed = false
    private var paused = false
    private var available = false
    private var selected = false
    private var weakSince: TimeInterval?
    private var pendingLockAt: TimeInterval?
    private var proposal: LockReason?
    private var failure: String?
    private var unconfirmed = false

    public init(settings: MonitorSettings = .init(), diagnosticOnly: Bool = true) {
        self.settings = settings
        self.diagnosticOnly = diagnosticOnly
    }

    public mutating func configure(settings: MonitorSettings, selected: Bool, lockAvailable: Bool,
                                   departureAction: DepartureAction = .lockScreen) {
        self.settings = settings
        self.selected = selected
        available = lockAvailable
        self.departureAction = departureAction
        resetReadings()
        clearFailure()
        refreshState()
    }

    public mutating func setAutomaticLocking(_ enabled: Bool) {
        diagnosticOnly = !enabled
        resetReadings()
        refreshState()
    }

    public mutating func setPaused(_ value: Bool) {
        paused = value
        resetReadings()
        refreshState()
    }

    public mutating func updateSession(_ value: SessionState) -> [MonitorEffect] {
        guard value != session else { return [] }
        let awaitingConfirmation = pendingLockAt != nil || unconfirmed
        let confirmed = awaitingConfirmation && value == departureAction.confirmingSession
        session = value
        resetReadings()
        clearFailure()
        if confirmed { pendingLockAt = nil }
        refreshState()
        return confirmed ? [.lockConfirmed] : []
    }

    public mutating func receive(rssi: Double, at now: TimeInterval) {
        guard now.isFinite, rssi.isFinite, (-127 ... -1).contains(rssi),
              canMonitor, pendingLockAt == nil else { return }
        if let last = lastSampleTime, now < last { return }
        lastSampleGap = lastSampleTime.map { now - $0 }
        if let last = lastSampleTime, now - last > 3 {
            samples.removeAll()
            weakSince = nil
        }
        lastSampleTime = now
        samples.removeAll { now - $0.time > 4 }
        samples.append((now, rssi))
        if samples.count > 20 { samples.removeFirst(samples.count - 20) }
        smoothedRSSI = samples.map(\.rssi).reduce(0, +) / Double(samples.count)
        if !signalIsWeak {
            armed = true
            weakSince = nil
            proposal = nil
            clearFailure()
        } else if armed && weakSince == nil {
            weakSince = now
        }
        refreshState()
    }

    public mutating func tick(at now: TimeInterval, secondsSinceInput: TimeInterval = .infinity) -> [MonitorEffect] {
        if let requested = pendingLockAt, now - requested >= departureAction.confirmationDelay {
            fail(departureAction.unconfirmedMessage)
            unconfirmed = true
            return [.lockFailed]
        }
        guard canMonitor, armed, failure == nil, pendingLockAt == nil,
              proposal == nil, let last = lastSampleTime else { return [] }
        let silence = now - last
        // Input never holds this one off: someone else using the Mac must not keep it unlocked.
        if silence >= settings.missingSignalDelay {
            return trigger(.missingSignal, at: now)
        }
        if silence > 3 {
            weakSince = nil
            refreshState()
            let delay = MonitorSettings.fadedSignalDelay
            return signalIsWeak && min(silence, secondsSinceInput) >= delay ? trigger(.fadedSignal, at: now) : []
        }
        if let weakSince, min(now - weakSince, secondsSinceInput) >= settings.weakSignalDelay {
            return trigger(.weakSignal, at: now)
        }
        return []
    }

    public mutating func manualLock(at now: TimeInterval) -> [MonitorEffect] {
        guard session == .unlocked, available, pendingLockAt == nil else { return [] }
        clearFailure()
        pendingLockAt = now
        refreshState()
        return [.requestLock(.manual)]
    }

    public mutating func lockInvocationFailed() -> [MonitorEffect] {
        guard pendingLockAt != nil else { return [] }
        fail(departureAction.invocationFailedMessage)
        return [.lockFailed]
    }

    private mutating func fail(_ message: String) {
        pendingLockAt = nil
        resetReadings()
        failure = message
        refreshState()
    }

    private mutating func clearFailure() {
        failure = nil
        unconfirmed = false
    }

    private var signalIsWeak: Bool {
        smoothedRSSI.map { $0 < settings.threshold } ?? false
    }

    private var canMonitor: Bool {
        selected && available && settings.isValid && !paused && session == .unlocked
    }

    private mutating func trigger(_ reason: LockReason, at now: TimeInterval) -> [MonitorEffect] {
        if diagnosticOnly {
            proposal = reason
            refreshState()
            return [.proposeLock(reason)]
        }
        pendingLockAt = now
        refreshState()
        return [.requestLock(reason)]
    }

    private mutating func resetReadings() {
        samples.removeAll()
        smoothedRSSI = nil
        lastSampleTime = nil
        lastSampleGap = nil
        weakSince = nil
        armed = false
        proposal = nil
        // An issued lock stays pending across pause/setup/session changes until verified.
    }

    private mutating func refreshState() {
        if let failure { state = .fault(failure) }
        else if pendingLockAt != nil { state = .verifyingLock }
        else if !available {
            state = .fault(departureAction.unavailableMessage)
        }
        else if !settings.isValid { state = .fault("Invalid monitoring settings.") }
        else if paused { state = .paused }
        else if session != .unlocked { state = .suspended }
        else if let proposal { state = .proposedLock(proposal) }
        else if !armed { state = .waitingForNearby }
        else if weakSince != nil { state = .weakSignal }
        else { state = .armed }
    }
}
