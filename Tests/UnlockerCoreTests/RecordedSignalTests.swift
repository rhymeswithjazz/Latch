import Foundation
import Testing
@testable import UnlockerCore

private struct RecordedSignals: Decodable {
    let walkAways: [[[Double]]]
    let recoveredDropouts: [[[Double]]]

    static func load() throws -> Self {
        let url = try #require(Bundle.module.url(forResource: "recorded-signals", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

private func triggers(in readings: [[Double]], thenSilentFor silence: Int, settings: MonitorSettings = .init(threshold: -100),
                      secondsSinceInput: TimeInterval = .infinity) -> [(reason: LockReason, time: Double)] {
    var monitor = ProximityMonitor()
    monitor.configure(settings: settings, selected: true, lockAvailable: true)
    _ = monitor.updateSession(.unlocked)
    let end = readings.last?[0] ?? 0
    var pending = readings[...]
    var found: [(LockReason, Double)] = []
    for second in 0 ... Int(end.rounded(.up)) + silence {
        let now = Double(second)
        while let next = pending.first, next[0] <= now {
            monitor.receive(rssi: next[1], at: next[0])
            pending.removeFirst()
        }
        for case .proposeLock(let reason) in monitor.tick(at: now, secondsSinceInput: secondsSinceInput) { found.append((reason, now)) }
    }
    return found
}

@Test func everyRecordedWalkAwayTriggersOnceAfterThirtySilentSeconds() throws {
    let recordings = try RecordedSignals.load().walkAways
    #expect(recordings.count == 29)
    for readings in recordings {
        let found = triggers(in: readings, thenSilentFor: 60)
        let last = try #require(readings.last)[0]
        #expect(found.map(\.reason) == [.missingSignal])
        #expect(found.allSatisfy { (30 ... 31).contains($0.time - last) })
    }
}

// The long weak-signal delay leaves only the faded-signal rule to catch these.
private let fadedSignalOnly = MonitorSettings(threshold: -84, weakSignalDelay: 60)

@Test func everyRecordedWalkAwayFadesAndTriggersWithinNineSilentSeconds() throws {
    for readings in try RecordedSignals.load().walkAways {
        let first = try #require(triggers(in: readings, thenSilentFor: 60, settings: fadedSignalOnly).first)
        let last = try #require(readings.last)[0]
        #expect(first.reason == .fadedSignal)
        #expect(first.time - last <= 9)
    }
}

@Test func typingHoldsOffRecordedDropoutsThatRecovered() throws {
    let dropouts = try RecordedSignals.load().recoveredDropouts
    #expect(dropouts.contains { !triggers(in: $0, thenSilentFor: 0, settings: fadedSignalOnly).isEmpty })
    for readings in dropouts {
        #expect(triggers(in: readings, thenSilentFor: 0, settings: fadedSignalOnly, secondsSinceInput: 0).isEmpty)
    }
}

@Test func recordedDropoutsThatRecoveredDoNotTrigger() throws {
    for readings in try RecordedSignals.load().recoveredDropouts {
        #expect(triggers(in: readings, thenSilentFor: 0).isEmpty)
    }
}
