import AppKit
import Observation
import ServiceManagement
import UnlockerCore
import UnlockerPlatform

struct LiveReadings: Equatable {
    var uptime: TimeInterval = 0
    var date = Date()
    var smoothedRSSI: Double?
    var sampleAge: TimeInterval?
    var canCalibrate = false
    var calibrationElapsed = 0
    var devices: [NearbyDevice] = []
    var history = SignalHistory()
}

enum MenuBarIcon {
    case watching, paused, needsAttention
}

@MainActor
@Observable
final class AppModel {
    let engine: MonitorEngine
    private(set) var live = LiveReadings()
    private(set) var loginEnabled = SMAppService.mainApp.status == .enabled
    private(set) var loginError: String?
    var threshold: Double
    var weakDelay: Double
    var missingDelay: Double
    var passive: Bool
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
        let settings = engine.configuration.settings
        threshold = settings.threshold
        weakDelay = settings.weakSignalDelay
        missingDelay = settings.missingSignalDelay
        passive = settings.passive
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
        live = LiveReadings(uptime: ProcessInfo.processInfo.systemUptime, date: Date(),
                            smoothedRSSI: engine.smoothedRSSI, sampleAge: engine.sampleAge,
                            canCalibrate: engine.canCalibrate, calibrationElapsed: engine.calibrationElapsed,
                            devices: engine.devices, history: engine.history)
    }

    var action: DepartureAction { engine.configuration.departureAction }
    var automatic: Bool { engine.configuration.automaticLocking }
    var selectedName: String { engine.configuration.deviceName ?? "No Watch selected" }
    var signal: String { live.smoothedRSSI.map { String(format: "%.0f dBm", $0) } ?? "No valid signal" }

    var needsSetup: Bool { engine.selectedID == nil || !engine.problems.isEmpty }

    var problems: [String] {
        MonitorProblem.allCases.compactMap { engine.problems[$0] } + [loginError].compactMap(\.self)
    }

    var menuBarIcon: MenuBarIcon {
        if engine.lastActionFailed { return .needsAttention }
        if case .fault = engine.state { return .needsAttention }
        return engine.paused ? .paused : .watching
    }

    var status: String {
        switch engine.state {
        case .waitingForNearby: engine.selectedID == nil ? "Select your Watch" : "Waiting for a nearby reading"
        case .armed: automatic && !engine.isTestingSignal ? "\(action.automaticModeTitle) armed" : "Observing proximity"
        case .weakSignal: "Weak signal. Timing departure…"
        case .paused: "Monitoring paused"
        case .suspended: "Monitoring suspended: \(engine.session == .screenSaver ? "screen saver running" : engine.session.rawValue)"
        case .verifyingLock: action.verifyingTitle
        case .proposedLock(let reason): "Would \(action.verb): \(reason == .weakSignal ? "weak signal" : "signal lost")"
        case .fault(let message): message
        }
    }

    var lastEvent: String {
        switch engine.lastOutcome {
        case nil: "No events yet"
        case .previewed(let reason): action.previewTitle(reason)
        case .requested(let reason): "\(action.manualTitle) requested: \(reason.rawValue)"
        case .confirmed: action.confirmedTitle
        case .failed: action.failedTitle
        }
    }

    func useCalibration() {
        engine.useCalibration()
        let settings = engine.configuration.settings
        threshold = settings.threshold
        weakDelay = settings.weakSignalDelay
        missingDelay = settings.missingSignalDelay
        passive = settings.passive
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
            loginEnabled = SMAppService.mainApp.status == .enabled
            if enabled && !loginEnabled { SMAppService.openSystemSettingsLoginItems() }
        } catch { loginError = "Launch at login: \(error.localizedDescription)" }
    }

    func revealDiagnostics() {
        NSWorkspace.shared.open(LocalStore.defaultDirectory)
    }
}
