import Foundation

public struct NearbyDevice: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var rssi: Int
    public var lastSeen: TimeInterval

    public init(id: UUID, name: String, rssi: Int, lastSeen: TimeInterval) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.lastSeen = lastSeen
    }
}

@MainActor
public protocol SignalSource: AnyObject {
    var onSample: ((UUID, Double, TimeInterval) -> Void)? { get set }
    var onDevices: (([NearbyDevice]) -> Void)? { get set }
    var onProblem: ((String?) -> Void)? { get set }
    var onEvent: ((String, String) -> Void)? { get set }
    func startDiscovery()
    func stopDiscovery()
    func select(_ id: UUID?, passive: Bool)
    func setMonitoring(_ enabled: Bool)
    func tick()
}

@MainActor
public protocol SessionReading: AnyObject {
    var onChange: ((SessionState) -> Void)? { get set }
    var secondsSinceInput: TimeInterval { get }
    func current() -> SessionState
}

@MainActor
public protocol DepartureActing {
    var isAvailable: Bool { get }
    func perform() async throws
}

@MainActor
public protocol MonitorStore: AnyObject {
    func load() throws -> SavedConfiguration
    func save(_ configuration: SavedConfiguration) throws
    func loadRecentActions() throws -> [RecentAction]
    func saveRecentActions(_ actions: [RecentAction]) throws
    func record(_ event: String, fields: [String: String]) throws
}

public struct MonitorClock: Sendable {
    public var uptime: @Sendable () -> TimeInterval
    public var date: @Sendable () -> Date

    public init(uptime: @escaping @Sendable () -> TimeInterval, date: @escaping @Sendable () -> Date) {
        self.uptime = uptime
        self.date = date
    }

    public static let system = MonitorClock(uptime: { ProcessInfo.processInfo.systemUptime }, date: { Date() })
}
