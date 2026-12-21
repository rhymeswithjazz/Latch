import UnlockerCore

extension DepartureAction {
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

    var walkAwayPromise: String {
        switch self {
        case .lockScreen: "Your Mac locks when you walk away."
        case .startScreenSaver: "The screen saver starts when you walk away."
        }
    }

    var verifyingTitle: String {
        switch self {
        case .lockScreen: "Locking your Mac"
        case .startScreenSaver: "Starting the screen saver"
        }
    }

    var unavailableTitle: String {
        switch self {
        case .lockScreen: "Latch can’t lock your Mac"
        case .startScreenSaver: "Latch can’t start the screen saver"
        }
    }

    func title(for result: RecentAction.Result) -> String {
        switch (self, result) {
        case (.lockScreen, .confirmed): "Mac locked"
        case (.lockScreen, .failed): "Mac didn’t lock"
        case (.lockScreen, .requested): "Asked macOS to lock"
        case (.lockScreen, .previewed): "Would have locked"
        case (.startScreenSaver, .confirmed): "Screen saver started"
        case (.startScreenSaver, .failed): "Screen saver didn’t start"
        case (.startScreenSaver, .requested): "Asked for the screen saver"
        case (.startScreenSaver, .previewed): "Would have started the screen saver"
        }
    }
}

extension LockReason {
    var explanation: String {
        switch self {
        case .weakSignal: "Your Watch signal stayed weak"
        case .fadedSignal: "Your Watch signal faded, then stopped"
        case .missingSignal: "Your Watch signal stopped"
        case .manual: "You ran it yourself"
        }
    }
}
