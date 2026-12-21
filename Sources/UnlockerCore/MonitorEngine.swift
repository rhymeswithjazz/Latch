import Foundation
import Observation

public enum MonitorProblem: Int, CaseIterable, Sendable {
    case storage, settings, diagnostics
}

// Observed properties change only on real transitions. Per-second readings are deliberately
// unobserved, so nothing redraws unless it asks for them through onTick.
@MainActor
@Observable
public final class MonitorEngine {
    public private(set) var configuration = SavedConfiguration()
    public private(set) var state: MonitorState = .waitingForNearby
    public private(set) var session: SessionState = .unknown
    public private(set) var paused = false
    public private(set) var scanning = false
    public private(set) var signalSourceProblem: String?
    public private(set) var calibrationPhase: CalibrationPhase = .idle
    public private(set) var recentActions: [RecentAction] = []
    public private(set) var lastActionFailed = false
    public private(set) var problems: [MonitorProblem: String] = [:]

    @ObservationIgnored public private(set) var devices: [NearbyDevice] = []
    @ObservationIgnored public private(set) var history = SignalHistory()
    @ObservationIgnored public var onTick: (() -> Void)?
    @ObservationIgnored private(set) var actionTask: Task<Void, Never>?
    @ObservationIgnored private var monitor = ProximityMonitor(diagnosticOnly: true)
    @ObservationIgnored private var calibration = CalibrationSession()
    @ObservationIgnored private var discoveryDeadline: TimeInterval?
    @ObservationIgnored private var lastRecordedState: MonitorState?

    private let signal: any SignalSource
    private let sessionReader: any SessionReading
    private let actions: [DepartureAction: any DepartureActing]
    private let clock: MonitorClock
    private var store: (any MonitorStore)?
    private var settingsReadable = false

    public init(signal: any SignalSource, session: any SessionReading,
                actions: [DepartureAction: any DepartureActing], clock: MonitorClock = .system,
                openStore: () throws -> any MonitorStore) {
        self.signal = signal
        sessionReader = session
        self.actions = actions
        self.clock = clock
        do {
            let store = try openStore()
            self.store = store
            recentActions = (try? store.loadRecentActions()) ?? []
            do {
                configuration = try store.load()
                settingsReadable = true
            } catch {
                problems[.settings] = "Could not read settings. The original file was kept. Reveal diagnostics to inspect it."
            }
        } catch {
            problems[.storage] = "Could not open local storage: \(error.localizedDescription)"
        }
    }

    public var selectedID: UUID? { configuration.deviceID }
    public var smoothedRSSI: Double? { monitor.smoothedRSSI }
    public var sampleAge: TimeInterval? { monitor.lastSampleTime.map { max(0, clock.uptime() - $0) } }
    public var calibrationElapsed: Int { max(0, Int(clock.uptime() - calibration.startedAt)) }

    public var canSave: Bool { settingsReadable }
    public var canChangeAction: Bool { canSave && !isVerifying && !isRecordingCalibration }
    public var canRunAction: Bool {
        actionAvailable && session == .unlocked && !isVerifying && !isRecordingCalibration
    }
    public var walkAwayAction: DepartureAction? {
        configuration.automaticLocking ? configuration.departureAction : nil
    }
    public var isTestingSignal: Bool { calibrationPhase.isInProgress }
    public var canAdjustSignal: Bool {
        canSave && selectedID != nil && !isVerifying && !isTestingSignal
    }
    public var canCalibrate: Bool {
        canSave && selectedID != nil && !paused && session == .unlocked && !isVerifying
            && sampleAge.map { $0 <= 3 } == true
    }

    private var secondsSinceInput: String { String(format: "%.0f", sessionReader.secondsSinceInput) }
    private var isVerifying: Bool { state == .verifyingLock }
    private var isRecordingCalibration: Bool { calibrationPhase == .desk || calibrationPhase == .walking }
    private var actionAvailable: Bool { actions[configuration.departureAction]?.isAvailable == true }

    public func start() {
        signal.onDevices = { [weak self] in self?.devices = $0 }
        signal.onProblem = { [weak self] in self?.signalSourceProblem = $0 }
        signal.onEvent = { [weak self] in self?.record($0, ["detail": $1]) }
        signal.onSample = { [weak self] in self?.receive(id: $0, rssi: $1, time: $2) }
        sessionReader.onChange = { [weak self] in self?.sessionChanged($0) }
        configureMonitor()
        record("launch", ["mode": configuration.automaticLocking ? "automaticLocking" : "preview",
                          "actionAvailable": String(actionAvailable),
                          "departureAction": configuration.departureAction.rawValue,
                          "deviceID": selectedID?.uuidString ?? "none",
                          "os": ProcessInfo.processInfo.operatingSystemVersionString])
        signal.select(selectedID, passive: configuration.settings.passive)
        tick()
    }

    public func tick() {
        let now = clock.uptime()
        calibration.tick(at: now)
        sessionChanged(sessionReader.current())
        signal.setMonitoring(session == .unlocked && !paused)
        signal.tick()
        if let discoveryDeadline, now >= discoveryDeadline { stopScanning() }
        process(monitor.tick(at: now, secondsSinceInput: sessionReader.secondsSinceInput))
        publish()
        if lastRecordedState != state {
            lastRecordedState = state
            record("state", state.logFields)
        }
        onTick?()
    }

    public func scan() {
        scanning = true
        discoveryDeadline = clock.uptime() + 60
        signal.startDiscovery()
    }

    public func select(_ device: NearbyDevice) {
        guard save({ $0.deviceID = device.id; $0.deviceName = device.name }) else { return }
        interruptCalibration("You chose a different Watch. Start the walk test again.")
        history.clear()
        configureMonitor()
        signal.select(device.id, passive: configuration.settings.passive)
        record("selected", ["deviceID": device.id.uuidString, "name": device.name])
        tick()
    }

    // nil does nothing on walk-away but keeps the last real choice for previews and the manual command.
    public func setWalkAwayAction(_ action: DepartureAction?) {
        let previous = configuration
        guard canChangeAction, action != walkAwayAction, save({
            $0.automaticLocking = action != nil
            if let action { $0.departureAction = action }
        }) else { return }
        interruptCalibration("The walk-away action changed. Start the walk test again.")
        if configuration.departureAction != previous.departureAction {
            configureMonitor()
            record("departureActionChanged", ["action": configuration.departureAction.rawValue])
        }
        if configuration.automaticLocking != previous.automaticLocking {
            record("automaticLocking", ["enabled": String(configuration.automaticLocking)])
        }
        tick()
    }

    public func setThreshold(_ threshold: Double) {
        guard canAdjustSignal, save({ $0.settings.threshold = threshold }) else { return }
        interruptCalibration("The walk-away point changed. Start the walk test again.")
        configureMonitor()
        record("signalLevelChanged", ["threshold": String(threshold)])
        tick()
    }

    public func setWeakSignalDelay(_ delay: TimeInterval) {
        changeSettings { $0.weakSignalDelay = delay }
    }

    public func setMissingSignalDelay(_ delay: TimeInterval) {
        changeSettings { $0.missingSignalDelay = delay }
    }

    public func setPassive(_ passive: Bool) {
        guard changeSettings({ $0.passive = passive }) else { return }
        signal.select(selectedID, passive: passive)
        tick()
    }

    @discardableResult
    private func changeSettings(_ change: (inout MonitorSettings) -> Void) -> Bool {
        guard canChangeAction, save({ change(&$0.settings) }) else { return false }
        interruptCalibration("The settings changed. Start the walk test again.")
        configureMonitor()
        let settings = configuration.settings
        record("settings", ["threshold": String(settings.threshold), "weakDelay": String(settings.weakSignalDelay),
                            "missingDelay": String(settings.missingSignalDelay), "passive": String(settings.passive)])
        tick()
        return true
    }

    public func togglePaused() {
        if !paused { interruptCalibration("The walk test stopped because Latch was paused.") }
        paused.toggle()
        monitor.setPaused(paused)
        record("pause", ["paused": String(paused)])
        tick()
    }

    public func runActionNow() {
        guard canRunAction else { return }
        sessionChanged(sessionReader.current())
        process(monitor.manualLock(at: clock.uptime()))
        publish()
    }

    public func startCalibration() {
        guard canCalibrate else { return }
        calibration.start(at: clock.uptime())
        history.clear()
        record("calibrationStarted")
        publish()
    }

    public func startCalibrationWalk() {
        guard canCalibrate else { return }
        calibration.startWalk(at: clock.uptime())
        record("calibrationWalkStarted")
        publish()
    }

    public func finishCalibrationWalk() {
        calibration.finishWalk(at: clock.uptime())
        if case .review(let result) = calibration.phase {
            record("calibrationSuggested", ["threshold": String(result.threshold)])
        }
        publish()
    }

    public func cancelCalibration() {
        calibration.cancel()
        publish()
    }

    public func useCalibration() {
        guard case .review(let result) = calibration.phase,
              save({ $0.settings.threshold = result.threshold }) else { return }
        calibration.cancel()
        configureMonitor()
        record("calibrationApplied", ["threshold": String(result.threshold)])
        tick()
    }

    public func record(_ event: String, _ fields: [String: String] = [:]) {
        guard let store else { return }
        do {
            try store.record(event, fields: fields)
            if problems[.diagnostics] != nil { problems[.diagnostics] = nil }
        } catch {
            problems[.diagnostics] = "Could not write diagnostics: \(error.localizedDescription)"
        }
    }

    private func save(_ change: (inout SavedConfiguration) -> Void) -> Bool {
        guard canSave, let store else { return false }
        var next = configuration
        change(&next)
        do {
            try store.save(next)
            configuration = next
            problems[.settings] = nil
            return true
        } catch {
            problems[.settings] = "Could not save settings: \(error.localizedDescription)"
            return false
        }
    }

    private func configureMonitor() {
        monitor.configure(settings: configuration.settings, selected: selectedID != nil,
                          lockAvailable: actionAvailable, departureAction: configuration.departureAction)
    }

    private func interruptCalibration(_ message: String) {
        switch calibration.phase {
        case .desk, .ready, .walking: calibration.cancel(message)
        case .review: calibration.cancel()
        case .idle, .failed: break
        }
        publish()
    }

    private func stopScanning() {
        scanning = false
        discoveryDeadline = nil
        signal.stopDiscovery()
    }

    private func receive(id: UUID, rssi: Double, time: TimeInterval) {
        guard id == selectedID else { return }
        guard rssi.isFinite, (-127 ... -1).contains(rssi) else {
            record("invalidRSSI", ["value": String(rssi)])
            return
        }
        calibration.tick(at: time)
        calibration.receive(rssi: rssi, at: time)
        monitor.receive(rssi: rssi, at: time)
        if let smoothed = monitor.smoothedRSSI { history.add(rssi: smoothed, at: time, date: clock.date()) }
        record("sample", ["deviceID": id.uuidString, "rssi": String(rssi),
                          "smoothedRSSI": monitor.smoothedRSSI.map { String(format: "%.0f dBm", $0) } ?? "No valid signal",
                          "gap": monitor.lastSampleGap.map { String($0) } ?? "first",
                          "secondsSinceInput": secondsSinceInput])
        publish()
    }

    private func sessionChanged(_ value: SessionState) {
        guard value != monitor.session else { return }
        if value != .unlocked {
            interruptCalibration("The walk test stopped because the screen saver started, or your Mac locked, slept or switched users.")
        }
        history.startSegment()
        process(monitor.updateSession(value))
        if value == .locked { lastActionFailed = false }
        record("session", ["state": value.rawValue])
        signal.setMonitoring(value == .unlocked && !paused)
        if value != .unlocked { stopScanning() }
        publish()
    }

    private func process(_ effects: [MonitorEffect]) {
        let action = configuration.departureAction
        for effect in effects {
            switch effect {
            case .proposeLock(let reason):
                if !isTestingSignal { remember(action, reason, .previewed) }
                record("wouldLock", ["reason": reason.rawValue, "action": action.rawValue,
                                     "secondsSinceInput": secondsSinceInput])
            case .requestLock(let reason):
                remember(action, reason, .requested)
                record("lockRequested", ["reason": reason.rawValue, "action": action.rawValue,
                                         "secondsSinceInput": secondsSinceInput])
                perform(action)
            case .lockConfirmed:
                updateLatestAction(.confirmed)
                lastActionFailed = false
                record("lockConfirmed", ["action": action.rawValue])
            case .lockFailed:
                updateLatestAction(.failed)
                lastActionFailed = monitor.session != .locked
                record("lockFailed", ["action": action.rawValue])
            }
        }
    }

    private func remember(_ action: DepartureAction, _ reason: LockReason, _ result: RecentAction.Result) {
        recentActions.insert(.init(date: clock.date(), action: action, reason: reason, result: result), at: 0)
        recentActions = Array(recentActions.prefix(RecentAction.limit))
        saveRecentActions()
    }

    private func updateLatestAction(_ result: RecentAction.Result) {
        guard !recentActions.isEmpty else { return }
        recentActions[0].result = result
        saveRecentActions()
    }

    private func saveRecentActions() {
        do { try store?.saveRecentActions(recentActions) }
        catch { problems[.diagnostics] = "Could not save recent actions: \(error.localizedDescription)" }
    }

    private func perform(_ action: DepartureAction) {
        guard let performer = actions[action] else { return }
        actionTask = Task { [weak self] in
            do { try await performer.perform() }
            catch {
                guard let self else { return }
                process(monitor.lockInvocationFailed())
                publish()
            }
        }
    }

    private func publish() {
        let actsAutomatically = configuration.automaticLocking && !calibration.phase.isInProgress
        if monitor.diagnosticOnly == actsAutomatically { monitor.setAutomaticLocking(actsAutomatically) }
        if state != monitor.state { state = monitor.state }
        if session != monitor.session { session = monitor.session }
        if calibrationPhase != calibration.phase { calibrationPhase = calibration.phase }
    }
}

private extension MonitorState {
    var logFields: [String: String] {
        switch self {
        case .waitingForNearby: ["state": "waitingForNearby"]
        case .armed: ["state": "armed"]
        case .weakSignal: ["state": "weakSignal"]
        case .paused: ["state": "paused"]
        case .suspended: ["state": "suspended"]
        case .verifyingLock: ["state": "verifyingAction"]
        case .proposedLock(let reason): ["state": "previewed", "reason": reason.rawValue]
        case .fault(let message): ["state": "fault", "detail": message]
        }
    }
}
