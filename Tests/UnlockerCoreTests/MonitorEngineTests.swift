import Foundation
import Testing
@testable import UnlockerCore

@MainActor
private final class FakeSignal: SignalSource {
    var onSample: ((UUID, Double, TimeInterval) -> Void)?
    var onDevices: (([NearbyDevice]) -> Void)?
    var onStatus: ((String) -> Void)?
    var onEvent: ((String, String) -> Void)?
    var selected: UUID?
    var monitoring = false
    var discovering = false
    func startDiscovery() { discovering = true }
    func stopDiscovery() { discovering = false }
    func select(_ id: UUID?, passive: Bool) { selected = id }
    func setMonitoring(_ enabled: Bool) { monitoring = enabled }
    func tick() {}
}

@MainActor
private final class FakeSession: SessionReading {
    var onChange: ((SessionState) -> Void)?
    var state = SessionState.unlocked
    var secondsSinceInput: TimeInterval = .infinity
    func current() -> SessionState { state }
}

@MainActor
private final class FakeAction: DepartureActing {
    var isAvailable = true
    var fails = false
    var runs = 0
    func perform() async throws {
        runs += 1
        if fails { throw CocoaError(.featureUnsupported) }
    }
}

@MainActor
private final class FakeStore: MonitorStore {
    var configuration: SavedConfiguration
    var loadFails = false
    var saveFails = false
    var recordFails = false
    var events: [String] = []
    init(_ configuration: SavedConfiguration) { self.configuration = configuration }
    func load() throws -> SavedConfiguration {
        if loadFails { throw CocoaError(.fileReadCorruptFile) }
        return configuration
    }
    func save(_ configuration: SavedConfiguration) throws {
        if saveFails { throw CocoaError(.fileWriteOutOfSpace) }
        self.configuration = configuration
    }
    func record(_ event: String, fields: [String: String]) throws {
        if recordFails { throw CocoaError(.fileWriteOutOfSpace) }
        events.append(event)
    }
}

private final class FakeTime: @unchecked Sendable { var now: TimeInterval = 0 }

@MainActor
private final class Rig {
    let watch = UUID()
    let signal = FakeSignal()
    let session = FakeSession()
    let lock = FakeAction()
    let saver = FakeAction()
    let store: FakeStore
    let time = FakeTime()
    let engine: MonitorEngine

    init(automatic: Bool = true, action: DepartureAction = .lockScreen, prepare: (FakeStore) -> Void = { _ in }) {
        var configuration = SavedConfiguration(deviceID: watch, deviceName: "Watch")
        configuration.automaticLocking = automatic
        configuration.departureAction = action
        let store = FakeStore(configuration)
        prepare(store)
        self.store = store
        let time = time
        engine = MonitorEngine(signal: signal, session: session, actions: [.lockScreen: lock, .startScreenSaver: saver],
                               clock: .init(uptime: { time.now }, date: { Date(timeIntervalSince1970: time.now) }),
                               openStore: { store })
        engine.start()
    }

    func pass(_ seconds: Int, rssi: Double? = nil) async {
        for _ in 0 ..< seconds {
            time.now += 1
            if let rssi { signal.onSample?(watch, rssi, time.now) }
            engine.tick()
            await engine.actionTask?.value
        }
    }

    func change(to state: SessionState) {
        session.state = state
        session.onChange?(state)
    }
}

@Test(arguments: DepartureAction.allCases) @MainActor
func walkingAwayRunsOnlyTheSelectedActionOnce(action: DepartureAction) async {
    let rig = Rig(action: action)
    await rig.pass(5, rssi: -50)
    #expect(rig.engine.state == .armed)
    await rig.pass(30)
    #expect(rig.lock.runs == (action == .lockScreen ? 1 : 0))
    #expect(rig.saver.runs == (action == .startScreenSaver ? 1 : 0))
    rig.change(to: action.confirmingSession)
    #expect(rig.engine.lastOutcome == .confirmed)
    #expect(!rig.signal.monitoring)
    await rig.pass(60)
    #expect(rig.lock.runs + rig.saver.runs == 1)
}

@Test @MainActor func typingHoldsOffTheActionWhileTheSignalIsWeak() async {
    let rig = Rig()
    await rig.pass(5, rssi: -50)
    rig.session.secondsSinceInput = 0
    await rig.pass(20, rssi: -90)
    #expect(rig.lock.runs == 0)
    rig.session.secondsSinceInput = 60
    await rig.pass(1, rssi: -90)
    #expect(rig.lock.runs == 1)
}

@Test @MainActor func previewModeNeverRunsTheAction() async {
    let rig = Rig(automatic: false)
    await rig.pass(5, rssi: -50)
    await rig.pass(40)
    #expect(rig.lock.runs == 0)
    #expect(rig.engine.lastOutcome == .previewed(.missingSignal))
    #expect(rig.engine.history.previews.count == 1)
}

@Test @MainActor func lateLockIsConfirmedAndNextWalkAwayStillLocks() async {
    let rig = Rig()
    await rig.pass(5, rssi: -50)
    await rig.pass(35)
    #expect(rig.engine.lastActionFailed)
    guard case .fault = rig.engine.state else { Issue.record("Expected a visible failure"); return }

    rig.change(to: .locked)
    #expect(rig.engine.lastOutcome == .confirmed)
    #expect(!rig.engine.lastActionFailed)
    rig.change(to: .unlocked)
    await rig.pass(5, rssi: -50)
    #expect(rig.engine.state == .armed)
    await rig.pass(30)
    #expect(rig.lock.runs == 2)
}

@Test @MainActor func failedActionStaysVisibleWhileMonitoringRecovers() async {
    let rig = Rig()
    rig.lock.fails = true
    await rig.pass(5, rssi: -50)
    await rig.pass(30)
    #expect(rig.engine.lastOutcome == .failed)
    await rig.pass(5, rssi: -50)
    #expect(rig.engine.state == .armed)
    #expect(rig.engine.lastActionFailed)

    rig.lock.fails = false
    await rig.pass(30)
    rig.change(to: .locked)
    #expect(!rig.engine.lastActionFailed)
}

@Test @MainActor func problemsClearOnceTheirCauseIsFixed() async {
    let rig = Rig()
    rig.store.saveFails = true
    rig.engine.setThreshold(-60)
    #expect(rig.engine.problems[.settings] != nil)
    #expect(rig.engine.configuration.settings.threshold == -75)
    rig.store.saveFails = false
    rig.engine.setThreshold(-60)
    #expect(rig.engine.problems.isEmpty)

    rig.store.recordFails = true
    await rig.pass(1, rssi: -50)
    #expect(rig.engine.problems[.diagnostics] != nil)
    rig.store.recordFails = false
    await rig.pass(1, rssi: -50)
    #expect(rig.engine.problems.isEmpty)
}

@Test @MainActor func unreadableSettingsAreNeverOverwritten() {
    let rig = Rig { $0.loadFails = true }
    let original = rig.store.configuration
    rig.engine.setWalkAwayAction(nil)
    rig.engine.select(.init(id: UUID(), name: "Other", rssi: -40, lastSeen: 0))
    #expect(rig.store.configuration == original)
    #expect(rig.engine.problems[.settings] != nil)
}

@Test @MainActor func calibrationPausesTheActionThenResumesItAndSavesOnlyTheThreshold() async {
    let rig = Rig()
    await rig.pass(2, rssi: -45)
    rig.engine.startCalibration()
    await rig.pass(11, rssi: -45)
    #expect(rig.engine.calibrationPhase == .ready)
    rig.engine.startCalibrationWalk()
    await rig.pass(10, rssi: -45)
    await rig.pass(15, rssi: -78)
    #expect(rig.lock.runs == 0)
    await rig.pass(5, rssi: -45)
    rig.engine.finishCalibrationWalk()
    rig.engine.useCalibration()
    #expect(rig.store.configuration.settings == MonitorSettings(threshold: -62))
    #expect(rig.engine.walkAwayAction == .lockScreen)
    await rig.pass(5, rssi: -45)
    await rig.pass(10, rssi: -78)
    #expect(rig.lock.runs == 1)
}

@Test @MainActor func lockingInterruptsCalibrationAndScanning() async {
    let rig = Rig(automatic: false)
    await rig.pass(2, rssi: -45)
    rig.engine.scan()
    rig.engine.startCalibration()
    rig.change(to: .locked)
    guard case .failed = rig.engine.calibrationPhase else { Issue.record("Expected interruption"); return }
    #expect(!rig.engine.scanning)
    #expect(!rig.signal.discovering)
}

@Test @MainActor func readingsFromOtherDevicesAreIgnored() async {
    let rig = Rig()
    rig.signal.onSample?(UUID(), -40, 1)
    await rig.pass(1)
    #expect(rig.engine.state == .waitingForNearby)
}

@Test @MainActor func abandonedCalibrationResumesTheAction() async {
    let rig = Rig()
    await rig.pass(2, rssi: -45)
    rig.engine.startCalibration()
    await rig.pass(125, rssi: -45)
    #expect(rig.engine.calibrationPhase == .ready)
    await rig.pass(10, rssi: -45)
    #expect(!rig.engine.isTestingSignal)
    await rig.pass(30)
    #expect(rig.lock.runs == 1)
}

@Test @MainActor func doNothingRemembersTheLastAction() async {
    let rig = Rig()
    rig.engine.setWalkAwayAction(.startScreenSaver)
    rig.engine.setWalkAwayAction(nil)
    #expect(rig.store.configuration.departureAction == .startScreenSaver)
    await rig.pass(5, rssi: -50)
    await rig.pass(40)
    #expect(rig.saver.runs == 0)

    rig.engine.toggleWalkAwayAction()
    #expect(rig.engine.walkAwayAction == .startScreenSaver)
    await rig.pass(5, rssi: -50)
    await rig.pass(30)
    #expect(rig.saver.runs == 1)
    #expect(rig.lock.runs == 0)
}
