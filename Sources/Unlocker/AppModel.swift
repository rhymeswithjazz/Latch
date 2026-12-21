import AppKit
import Observation
import ServiceManagement
import UnlockerCore
import UnlockerPlatform

struct LiveReadings: Equatable {
    var uptime: TimeInterval = 0
    var date = Date()
    var status: MonitorStatus?
    var smoothedRSSI: Double?
    var isFresh = false
    var canCalibrate = false
    var calibrationElapsed = 0
    var devices: [NearbyDevice] = []
    var history = SignalHistory()
}

@MainActor
@Observable
final class AppModel {
    let engine: MonitorEngine
    private(set) var live = LiveReadings()
    private(set) var loginEnabled = SMAppService.mainApp.status == .enabled
    private(set) var loginError: String?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored var isWindowVisible = false {
        didSet {
            guard isWindowVisible, !oldValue else { return }
            loginEnabled = SMAppService.mainApp.status == .enabled
            refreshLive()
        }
    }

    init(engine: MonitorEngine) {
        self.engine = engine
    }

    convenience init() {
        self.init(engine: MonitorEngine(signal: BluetoothMonitor(), session: SessionMonitor(),
                                        actions: [.lockScreen: ScreenLock(), .startScreenSaver: ScreenSaver()],
                                        openStore: { try LocalStore() }))
    }

    func start() {
        engine.onTick = { [weak self] in
            guard let self, isWindowVisible else { return }
            refreshLive()
        }
        engine.start()
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [engine] _ in
            MainActor.assumeIsolated { engine.tick() }
        }
        timer.tolerance = 0.2
        self.timer = timer
    }

    func refreshLive() {
        live = LiveReadings(uptime: ProcessInfo.processInfo.systemUptime, date: Date(), status: engine.status,
                            smoothedRSSI: engine.smoothedRSSI, isFresh: engine.sampleAge.map { $0 <= 3 } == true,
                            canCalibrate: engine.canCalibrate, calibrationElapsed: engine.calibrationElapsed,
                            devices: engine.devices, history: engine.history)
    }

    var status: MonitorStatus { live.status ?? engine.status }
    var action: DepartureAction { engine.configuration.departureAction }
    var threshold: Double { engine.configuration.settings.threshold }
    var needsSetup: Bool { engine.selectedID == nil || !engine.problems.isEmpty }

    var problems: [String] {
        MonitorProblem.allCases.compactMap { engine.problems[$0] } + [loginError].compactMap(\.self)
    }

    var glyph: LatchGlyph {
        if engine.lastActionFailed { return .needsAttention }
        if case .fault = engine.state { return .needsAttention }
        return engine.paused ? .paused : .watching
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
            loginEnabled = SMAppService.mainApp.status == .enabled
            if enabled && !loginEnabled { SMAppService.openSystemSettingsLoginItems() }
        } catch { loginError = "Open at login: \(error.localizedDescription)" }
    }

    func revealDiagnostics() {
        NSWorkspace.shared.open(LocalStore.defaultDirectory)
    }
}
