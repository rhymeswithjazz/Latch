import SwiftUI
import UnlockerCore

struct WatchSettings: View {
    let model: AppModel
    @State private var choosingWatch = false

    private var engine: MonitorEngine { model.engine }

    var body: some View {
        Form {
            Section { watch }
            Section("Walk-away point") {
                VStack(alignment: .leading, spacing: 10) {
                    SignalStrip(watch: model.live.isFresh ? model.live.smoothedRSSI : nil, limit: model.threshold,
                                ends: ("Acts sooner", "Lets you go farther")) { engine.setThreshold($0) }
                        .disabled(!engine.canAdjustSignal)
                        .opacity(engine.selectedID == nil ? 0.45 : 1)
                    Text("Drag the line to change it. Walls and your body weaken the signal too, so this is not an exact distance.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent {
                    Button("Start Walk Test…") { engine.startCalibration() }
                        .buttonStyle(.borderedProminent).disabled(!model.live.canCalibrate)
                } label: {
                    Text("Set it with a short walk")
                    Text(model.live.canCalibrate ? "Takes about a minute. Latch won’t act during the test."
                         : "Wear your Watch near your Mac to start.")
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $choosingWatch) { WatchPicker(model: model) }
        .sheet(isPresented: Binding(get: { engine.calibrationPhase != .idle }, set: { if !$0 { engine.cancelCalibration() } })) {
            WalkTest(model: model)
        }
    }

    private var watch: some View {
        LabeledContent {
            if engine.selectedID == nil {
                Button("Choose Watch…") { choosingWatch = true }.buttonStyle(.borderedProminent)
            } else {
                Button("Change Watch…") { choosingWatch = true }
            }
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(engine.configuration.deviceName ?? "No Watch chosen")
                    Text(connection).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "applewatch").foregroundStyle(.teal)
            }
        }
    }

    private var connection: String {
        if engine.selectedID == nil { return "Latch needs to know which Watch is yours." }
        if model.live.isFresh { return "Connected" }
        if engine.paused { return "Paused" }
        return engine.signalSourceProblem ?? "Not in range"
    }
}
