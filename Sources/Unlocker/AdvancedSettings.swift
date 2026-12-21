import Charts
import SwiftUI
import UnlockerCore

struct AdvancedSettings: View {
    let model: AppModel
    @ObservedObject var updater: SoftwareUpdater

    private var settings: MonitorSettings { model.engine.configuration.settings }

    var body: some View {
        Form {
            Section {
                delay("Weak signal", "Act after the signal stays past the walk-away point this long.",
                      value: settings.weakSignalDelay, in: 1 ... 60, step: 1) { model.engine.setWeakSignalDelay($0) }
                delay("No signal", "Act after this long without a reading, even while you’re typing.",
                      value: settings.missingSignalDelay, in: 5 ... 300, step: 5) { model.engine.setMissingSignalDelay($0) }
            } header: {
                Text("Timing")
            } footer: {
                Text("If the signal was already weak when it stopped, Latch waits only \(Int(MonitorSettings.fadedSignalDelay)) seconds. Typing or using the mouse holds it off.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(!model.engine.canChangeAction)
            Section("Signal, last 3 minutes") {
                SignalChart(live: model.live, threshold: settings.threshold, actions: model.engine.recentActions)
            }
            Section {
                Toggle(isOn: Binding(get: { settings.passive }, set: { model.engine.setPassive($0) })) {
                    Text("Passive scanning")
                    Text("Doesn’t hold a connection. Readings may come less often.")
                }
                .disabled(!model.engine.canChangeAction)
                if updater.isEnabled {
                    Toggle("Include test builds", isOn: $updater.includeTestBuilds)
                }
                LabeledContent {
                    Button("Show in Finder") { model.revealDiagnostics() }
                } label: {
                    Text("Logs")
                    Text("They stay on this Mac.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func delay(_ title: String, _ detail: String, value: Double, in range: ClosedRange<Double>, step: Double,
                       set: @escaping @MainActor (Double) -> Void) -> some View {
        LabeledContent {
            Text("\(Int(value)) s").monospacedDigit()
            Stepper(title, value: Binding(get: { value }, set: { set($0) }), in: range, step: step).labelsHidden()
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

private struct SignalChart: View {
    let live: LiveReadings
    let threshold: Double
    let actions: [RecentAction]

    private var start: Date { live.date.addingTimeInterval(-180) }
    private var shownActions: [RecentAction] { actions.filter { $0.date >= start } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 18) {
                Label(live.isFresh ? live.smoothedRSSI.map { "Now \(Int($0)) dBm" } ?? "No signal" : "No signal", systemImage: "circle.fill")
                    .foregroundStyle(.teal)
                Label("Walk-away point \(Int(threshold)) dBm", systemImage: "line.horizontal.3")
                    .foregroundStyle(.secondary)
                if !shownActions.isEmpty {
                    Label("Latch acted", systemImage: "poweron").foregroundStyle(.orange)
                }
            }
            .font(.caption.monospacedDigit())
            Chart {
                ForEach(live.history.points.filter { $0.date >= start }) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Signal", point.rssi), series: .value("Segment", point.segment))
                        .foregroundStyle(.teal)
                }
                RuleMark(y: .value("Walk-away point", threshold))
                    .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                ForEach(shownActions) { action in
                    RuleMark(x: .value("Latch acted", action.date)).foregroundStyle(.orange)
                }
            }
            .chartXScale(domain: start ... live.date)
            .chartYScale(domain: -105 ... -35)
            .chartPlotStyle { $0.clipped() }
            .chartXAxis { AxisMarks(values: .stride(by: .minute)) { _ in
                AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute())
            } }
            .frame(height: 130)
            .accessibilityLabel("Watch signal over the last 3 minutes. Walk-away point \(Int(threshold)) decibels.")
        }
    }
}
