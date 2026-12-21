import Foundation

public struct RecentAction: Codable, Equatable, Identifiable, Sendable {
    public enum Result: String, Codable, Sendable {
        case previewed, requested, confirmed, failed
    }

    public static let limit = 3

    public let id: UUID
    public let date: Date
    public let action: DepartureAction
    public let reason: LockReason
    public internal(set) var result: Result

    public init(id: UUID = UUID(), date: Date, action: DepartureAction, reason: LockReason, result: Result) {
        self.id = id
        self.date = date
        self.action = action
        self.reason = reason
        self.result = result
    }
}
