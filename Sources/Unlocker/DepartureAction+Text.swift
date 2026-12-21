import UnlockerCore

extension DepartureAction {
    var verb: String {
        switch self {
        case .lockScreen: "lock"
        case .startScreenSaver: "start the screen saver"
        }
    }
    var automaticModeTitle: String {
        switch self {
        case .lockScreen: "Automatic locking"
        case .startScreenSaver: "Automatic screen saver"
        }
    }
    var title: String {
        switch self {
        case .lockScreen: "Lock Screen"
        case .startScreenSaver: "Start Screen Saver"
        }
    }
    var manualTitle: String {
        switch self {
        case .lockScreen: "Lock Now"
        case .startScreenSaver: "Start Screen Saver Now"
        }
    }
    var verifyingTitle: String {
        switch self {
        case .lockScreen: "Waiting for lock confirmation"
        case .startScreenSaver: "Waiting for screen saver confirmation"
        }
    }
    var confirmedTitle: String {
        switch self {
        case .lockScreen: "Mac lock confirmed"
        case .startScreenSaver: "Screen saver started"
        }
    }
    var failedTitle: String {
        switch self {
        case .lockScreen: "Lock failed"
        case .startScreenSaver: "Screen saver failed to start"
        }
    }
    var symbolName: String {
        switch self {
        case .lockScreen: "lock.fill"
        case .startScreenSaver: "sparkles.rectangle.stack"
        }
    }

    func previewTitle(_ reason: LockReason) -> String {
        switch reason {
        case .weakSignal: "Would \(verb): Watch stayed beyond the signal threshold"
        case .fadedSignal: "Would \(verb): Watch signal faded, then stopped"
        case .missingSignal, .manual: "Would \(verb): Watch signal was lost"
        }
    }
}
