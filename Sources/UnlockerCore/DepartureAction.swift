import Foundation

public enum DepartureAction: String, Codable, CaseIterable, Sendable {
    case lockScreen, startScreenSaver

    var confirmingSession: SessionState {
        switch self {
        case .lockScreen: .locked
        case .startScreenSaver: .screenSaver
        }
    }

    var confirmationDelay: TimeInterval {
        switch self {
        case .lockScreen: 3
        case .startScreenSaver: 10
        }
    }

    var unavailableMessage: String {
        switch self {
        case .lockScreen: "The macOS lock function is unavailable."
        case .startScreenSaver: "The macOS screen saver is unavailable."
        }
    }

    var unconfirmedMessage: String {
        switch self {
        case .lockScreen: "Lock was not confirmed. Check the Mac, then retry Lock Now."
        case .startScreenSaver: "Screen saver start was not confirmed. Retry Start Screen Saver Now."
        }
    }

    var invocationFailedMessage: String {
        switch self {
        case .lockScreen: "The macOS lock function failed. Monitoring resumes when your Watch is nearby."
        case .startScreenSaver: "The screen saver could not start. Monitoring resumes when your Watch is nearby."
        }
    }
}
