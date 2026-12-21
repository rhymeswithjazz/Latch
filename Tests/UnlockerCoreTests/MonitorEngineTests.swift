import Foundation
import Testing
@testable import UnlockerCore

@MainActor
private final class FakeSignal: SignalSource {
    var onSample: ((UUID, Double, TimeInterval) -> Void)?
    var onDevices: (([NearbyDevice]) -> Void)?
    var onProblem: ((String?) -> Void)?
    var onEvent: ((String, String) -> Void)?
    var selected: UUID?
    var selections = 0
    var monitoring = false
    var discovering = false
    func startDiscovery() { discovering = true }
    func stopDiscovery() { discovering = false }
    func select(_ id: UUID?, passive: Bool) { selected = id; selections += 1 }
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
    var recentActions: [RecentAction] = []
    init(_ configuration: SavedConfiguration) { self.configuration = configuration }
    func load() throws -> SavedConfiguration {
        if loadFails { throw CocoaError(.fileReadCorruptFile) }
        return configuration
    }
    func save(_ configuration: SavedConfiguration) throws {
        if saveFails { throw CocoaError(.fileWriteOutOfSpace) }
        self.configuration = configuration
    }
    func loadRecentActions() throws -> [RecentAction] { recentActions }
    func saveRecentActions(_ actions: [RecentAction]) throws { recentActions = actions }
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
    #expect(rig.engine.recentActions.first?.result == .confirmed)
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
    #expect(rig.engine.recentActions.map(\.result) == [.previewed])
    #expect(rig.engine.recentActions.first?.reason == .missingSignal)
}

@Test @MainActor func lateLockIsConfirmedAndNextWalkAwayStillLocks() async {
    let rig = Rig()
    await rig.pass(5, rssi: -50)
    await rig.pass(35)
    #expect(rig.engine.lastActionFailed)
    guard case .fault = rig.engine.state else { Issue.record("Expected a visible failure"); return }

    rig.change(to: .locked)
    #expect(rig.engine.recentActions.first?.result == .confirmed)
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
    #expect(rig.engine.recentActions.first?.result == .failed)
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

    rig.engine.setWalkAwayAction(rig.engine.configuration.departureAction)
    #expect(rig.engine.walkAwayAction == .startScreenSaver)
    await rig.pass(5, rssi: -50)
    await rig.pass(30)
    #expect(rig.saver.runs == 1)
    #expect(rig.lock.runs == 0)
}

@Test @MainActor func recentActionsKeepTheLatestFewAndSurviveRelaunch() async {
    let rig = Rig()
    for _ in 0 ... RecentAction.limit {
        await rig.pass(5, rssi: -50)
        await rig.pass(30)
        rig.change(to: .locked)
        rig.change(to: .unlocked)
    }
    let recent = rig.engine.recentActions
    #expect(recent.count == RecentAction.limit)
    #expect(recent == recent.sorted { $0.date > $1.date })
    #expect(recent.allSatisfy { $0.result == .confirmed && $0.reason == .missingSignal })
    #expect(Rig { $0.recentActions = rig.store.recentActions }.engine.recentActions == recent)
}

@Test @MainActor func changingADelayKeepsTheConnection() {
    let rig = Rig()
    let before = rig.signal.selections
    rig.engine.setWeakSignalDelay(15)
    rig.engine.setMissingSignalDelay(60)
    #expect(rig.store.configuration.settings == MonitorSettings(weakSignalDelay: 15, missingSignalDelay: 60))
    #expect(rig.signal.selections == before)
    rig.engine.setPassive(true)
    #expect(rig.signal.selections == before + 1)
}
