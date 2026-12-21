import Foundation

public struct ConnectionPolicy: Sendable {
    public enum Link: Sendable { case disconnected, connecting, connected }
    public enum Command: Equatable, Sendable { case connect, restartConnection, readSignal, dropSilentConnection }

    private static let readTimeout: TimeInterval = 5
    // Core Bluetooth never times out a pending connection; this only recovers one that is stuck.
    private static let stuckConnectionTimeout: TimeInterval = 60
    private static let retryDelay: TimeInterval = 3

    private var connectingSince: TimeInterval?
    private var readRequestedAt: TimeInterval?
    private var retryAfter: TimeInterval = 0

    public init() {}

    public static func needsScan(discovering: Bool, monitoring: Bool, passive: Bool, link: Link) -> Bool {
        discovering || (monitoring && (passive || link != .connected))
    }

    public mutating func next(link: Link, at now: TimeInterval) -> Command? {
        switch link {
        case .disconnected:
            guard now >= retryAfter else { return nil }
            connectingSince = now
            readRequestedAt = nil
            return .connect
        case .connecting:
            let since = connectingSince ?? now
            connectingSince = since
            guard now - since >= Self.stuckConnectionTimeout else { return nil }
            connectionEnded(at: now)
            return .restartConnection
        case .connected:
            connectingSince = nil
            guard let requested = readRequestedAt else {
                readRequestedAt = now
                return .readSignal
            }
            guard now - requested >= Self.readTimeout else { return nil }
            connectionEnded(at: now)
            return .dropSilentConnection
        }
    }

    public mutating func signalRead() { readRequestedAt = nil }

    public mutating func connectionEnded(at now: TimeInterval) {
        connectingSince = nil
        readRequestedAt = nil
        retryAfter = now + Self.retryDelay
    }

    public mutating func reset() { self = Self() }
}
