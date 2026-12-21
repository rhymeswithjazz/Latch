import SwiftUI
import UnlockerCore

struct GeneralSettings: View {
    let model: AppModel
    @ObservedObject var updater: SoftwareUpdater
    let chooseWatch: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(model: model, chooseWatch: chooseWatch).padding([.horizontal, .top], 24)
            Form {
                if !model.problems.isEmpty {
                    Section {
                        ForEach(model.problems, id: \.self) { Text($0).foregroundStyle(.red).textSelection(.enabled) }
                    }
                }
                walkAway
                RecentActions(actions: model.engine.recentActions)
                Section {
                    Toggle("Open Latch at login", isOn: Binding(get: { model.loginEnabled }, set: { model.setLogin($0) }))
                    updates
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Quit Latch") { NSApp.terminate(nil) }
            }
            .padding([.horizontal, .bottom], 20)
        }
    }

    private var walkAway: some View {
        Section {
            Picker(selection: Binding(get: { model.engine.walkAwayAction }, set: { model.engine.setWalkAwayAction($0) })) {
                ForEach(DepartureAction.allCases.reversed(), id: \.self) { Text($0.title).tag(Optional($0)) }
                Text("Do Nothing").tag(DepartureAction?.none)
            } label: {
                Text("When I walk away")
                switch model.engine.walkAwayAction {
                case .startScreenSaver: Text("Your Lock Screen settings decide when a password is needed.")
                case nil: Text("Recent shows when Latch would have acted.")
                case .lockScreen: EmptyView()
                }
            }
            .disabled(!model.engine.canChangeAction)
        }
    }

    @ViewBuilder private var updates: some View {
        if updater.isEnabled {
            LabeledContent {
                Button("Check Now") { updater.checkForUpdates() }.disabled(!updater.canCheckForUpdates)
                Toggle("Update automatically", isOn: Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.setAutomaticallyChecks($0) }))
                    .labelsHidden()
            } label: {
                Text("Check for updates automatically")
                Text(version)
            }
        } else {
            LabeledContent("Updates", value: "Off in development builds")
        }
    }

    private var version: String {
        "Latch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")"
    }
}

private struct StatusHeader: View {
    let model: AppModel
    let chooseWatch: () -> Void

    private var status: MonitorStatus { model.status }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                badge
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.title).font(.title3.bold())
                    Text(status.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                button
            }
            SignalStrip(watch: model.live.isFresh ? model.live.smoothedRSSI : nil, limit: model.threshold,
                        tint: status.tone == .leaving ? .orange : .teal)
                .opacity(model.engine.paused || model.engine.selectedID == nil ? 0.45 : 1)
        }
    }

    private var badge: some View {
        let isActive = status.tone == .watching || status.tone == .leaving
        return Image(nsImage: (status.tone == .problem ? LatchGlyph.needsAttention : isActive ? .watching : .paused).image)
            .resizable().scaledToFit().frame(width: 30, height: 27)
            .foregroundStyle(status.tone == .problem ? .orange : isActive ? .white : .secondary)
            .frame(width: 46, height: 46)
            .background(isActive ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.09, green: 0.25, blue: 0.5), Color(red: 0.02, green: 0.08, blue: 0.29)],
                                                               startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(.quaternary),
                        in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var button: some View {
        if model.engine.selectedID == nil {
            Button("Choose Watch…", action: chooseWatch).buttonStyle(.borderedProminent)
        } else if model.engine.lastActionFailed {
            Button("Try Now") { model.engine.runActionNow() }.disabled(!model.engine.canRunAction)
        } else {
            Button(model.engine.paused ? "Resume" : "Pause") { model.engine.togglePaused() }
        }
    }
}

private struct RecentActions: View {
    let actions: [RecentAction]

    var body: some View {
        Section("Recent") {
            if actions.isEmpty {
                Text("Nothing yet").foregroundStyle(.secondary)
            }
            ForEach(actions) { recent in
                LabeledContent {
                    Text(recent.date, format: Calendar.current.isDateInToday(recent.date)
                         ? .dateTime.hour().minute() : .dateTime.weekday().hour().minute())
                        .monospacedDigit()
                } label: {
                    Text(recent.action.title(for: recent.result))
                    Text(recent.reason.explanation)
                }
            }
        }
    }
}
