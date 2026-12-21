import Testing
@testable import UnlockerCore

@Test func pendingConnectionIsLeftOpenThenRestartedOnlyWhenStuck() {
    var policy = ConnectionPolicy()
    #expect(policy.next(link: .disconnected, at: 100) == .connect)
    for time in 101 ..< 160 { #expect(policy.next(link: .connecting, at: Double(time)) == nil) }
    #expect(policy.next(link: .connecting, at: 160) == .restartConnection)
    #expect(policy.next(link: .disconnected, at: 162) == nil)
    #expect(policy.next(link: .disconnected, at: 163) == .connect)
}

@Test func connectedWatchIsReadOneRequestAtATime() {
    var policy = ConnectionPolicy()
    #expect(policy.next(link: .connected, at: 0) == .readSignal)
    #expect(policy.next(link: .connected, at: 1) == nil)
    policy.signalRead()
    #expect(policy.next(link: .connected, at: 2) == .readSignal)
    #expect(policy.next(link: .connected, at: 7) == .dropSilentConnection)
}

@Test func lostConnectionRetriesAfterAShortWait() {
    var policy = ConnectionPolicy()
    policy.connectionEnded(at: 10)
    #expect(policy.next(link: .disconnected, at: 12) == nil)
    #expect(policy.next(link: .disconnected, at: 13) == .connect)
}

@Test func scanningStopsOnceConnectedUnlessItIsNeeded() {
    func scans(discovering: Bool = false, monitoring: Bool = true, passive: Bool = false,
               link: ConnectionPolicy.Link = .connected) -> Bool {
        ConnectionPolicy.needsScan(discovering: discovering, monitoring: monitoring, passive: passive, link: link)
    }
    #expect(!scans())
    #expect(scans(link: .connecting))
    #expect(scans(passive: true))
    #expect(scans(discovering: true, monitoring: false))
    #expect(!scans(monitoring: false, link: .disconnected))
}
