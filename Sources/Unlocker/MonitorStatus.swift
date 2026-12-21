import UnlockerCore

struct MonitorStatus: Equatable {
    enum Tone { case watching, leaving, idle, problem }

    var title: String
    var note: String
    var next: String?
    var tone: Tone

    var detail: String { [note, next].compactMap(\.self).joined(separator: " ") }
    var menuNote: String { note.hasSuffix(".") ? String(note.dropLast()) : note }
}

extension MonitorEngine {
    var status: MonitorStatus {
        let action = configuration.departureAction
        if selectedID == nil {
            return .init(title: "Choose your Watch", note: "Latch needs to know which Watch is yours.", tone: .idle)
        }
        if isTestingSignal {
            return .init(title: "Walk test running", note: "Latch won’t act until it ends.", tone: .idle)
        }
        if lastActionFailed {
            return .init(title: action.title(for: .failed), note: paused ? "Latch is paused." : "Latch is still watching.",
                         next: "Try it now to check that it works.", tone: .problem)
        }
        switch state {
        case .waitingForNearby:
            if let signalSourceProblem {
                return .init(title: "Latch can’t see your Watch", note: signalSourceProblem + ".", tone: .problem)
            }
            if let sampleAge, sampleAge <= 3 {
                return .init(title: "Your Watch is too far away", note: "Its signal is past the walk-away point.",
                             next: "Latch starts watching once it’s closer.", tone: .idle)
            }
            return .init(title: "Looking for your Watch", note: "Latch starts watching once it’s nearby.", tone: .idle)
        case .armed:
            if let sampleAge, sampleAge > 3 {
                return .init(title: "Looks like you’re leaving", note: "The signal stopped.",
                             next: "Latch is waiting a little to be sure.", tone: .leaving)
            }
            return .init(title: "Latch is watching", note: "Your Watch is nearby.",
                         next: walkAwayAction?.walkAwayPromise ?? "Nothing happens when you walk away.", tone: .watching)
        case .weakSignal:
            return .init(title: "Looks like you’re leaving", note: "The signal is weak.",
                         next: "Latch is waiting a little to be sure.", tone: .leaving)
        case .paused:
            return .init(title: "Latch is paused", note: "Nothing happens when you walk away.",
                         next: "Resume to start watching again.", tone: .idle)
        case .suspended:
            return .init(title: "Latch is resting", note: "It starts watching again when you’re back.", tone: .idle)
        case .verifyingLock:
            return .init(title: action.verifyingTitle, note: "Waiting for macOS to confirm.", tone: .leaving)
        case .proposedLock:
            return .init(title: action.title(for: .previewed), note: "You chose Do Nothing, so nothing happened.", tone: .leaving)
        case .fault(let message):
            return .init(title: action.unavailableTitle, note: message, tone: .problem)
        }
    }
}
