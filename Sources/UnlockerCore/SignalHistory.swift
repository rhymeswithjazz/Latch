import Foundation

public struct SignalHistory: Equatable, Sendable {
    public struct Point: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let date: Date
        public let rssi: Double
        public let segment: Int
    }

    public struct Preview: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let date: Date
        public let reason: LockReason
    }

    public private(set) var points: [Point] = []
    public private(set) var previews: [Preview] = []
    private var segment = 0
    private var lastSampleTime: TimeInterval?

    public init() {}

    mutating func add(rssi: Double, at now: TimeInterval, date: Date) {
        if let lastSampleTime, now - lastSampleTime > 3 { startSegment() }
        lastSampleTime = now
        points.append(.init(date: date, rssi: rssi, segment: segment))
        points.removeAll { date.timeIntervalSince($0.date) > 300 }
        points = points.suffix(600)
    }

    mutating func addPreview(_ reason: LockReason, date: Date) {
        previews.insert(.init(date: date, reason: reason), at: 0)
        previews = Array(previews.prefix(20))
    }

    mutating func startSegment() { segment += 1 }
    mutating func clearPreviews() { previews = [] }

    mutating func clear() {
        points = []
        previews = []
        lastSampleTime = nil
        startSegment()
    }
}
