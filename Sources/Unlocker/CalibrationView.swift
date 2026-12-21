import SwiftUI
import Charts
import UnlockerCore

struct CalibrationView: View {
    @Bindable var model: AppModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Find your walk-away setting").font(.title2.bold())
                switch model.engine.calibrationPhase {
                case .idle:
                    Text("We’ll measure your Watch at your desk, then while you walk away and return. Your walk-away action is paused during the test.")
                    Text("1. Sit at your laptop with your Watch on.\n2. Record your desk signal for 10 seconds.\n3. Walk to your chosen spot, stay 15 seconds, then return.")
                        .foregroundStyle(.secondary)
                    Button("Record my desk signal") { model.engine.startCalibration() }
                        .buttonStyle(.borderedProminent).disabled(!model.live.canCalibrate)
                    if !model.live.canCalibrate {
                        Text("Select your Watch, resume monitoring, and wait for a fresh signal before starting.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                case .desk:
                    Text("Step 1 · Stay at your desk").font(.headline)
                    Text("Wear your Watch normally. Recording for \(max(0, 10 - model.live.calibrationElapsed)) more seconds…")
                    ProgressView(value: Double(min(10, model.live.calibrationElapsed)), total: 10)
                    Button("Cancel test") { model.engine.cancelCalibration() }
                case .ready:
                    Text("Step 2 · Take a short walk").font(.headline)
                    Text("Your desk signal is recorded. Click below, walk to the spot where you want Latch to \(model.action.verb), and stay there for 15 seconds. Then come back and click “I’m back.”")
                    Text("You don’t need to read the screen while you’re away. Finish within two minutes.")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Start walk-away test") { model.engine.startCalibrationWalk() }
                            .buttonStyle(.borderedProminent).disabled(!model.live.canCalibrate)
                        Button("Cancel") { model.engine.cancelCalibration() }
                    }
                case .walking:
                    Text("Step 2 · Recording your walk").font(.headline)
                    Text("Walk to your chosen spot, stay for 15 seconds, then return to your laptop.")
                    Text("Recording: \(model.live.calibrationElapsed) seconds · limit 2 minutes")
                        .monospacedDigit().foregroundStyle(.secondary)
                    HStack {
                        Button("I’m back — review my test") { model.engine.finishCalibrationWalk() }
                            .buttonStyle(.borderedProminent).disabled(model.live.calibrationElapsed < 10)
                        Button("Cancel test") { model.engine.cancelCalibration() }
                    }
                case .review(let result):
                    Text(model.engine.calibrationSaved ? "Setting saved" : "Step 3 · Review your setting").font(.headline)
                    HStack(spacing: 24) {
                        measurement("At your desk", result.deskRSSI)
                        measurement("While away", result.awayRSSI)
                        measurement("Suggested threshold", result.threshold)
                    }
                    if model.engine.calibrationSaved {
                        Text("Walk away once more and return to check it. \(model.automatic ? "Latch will \(model.action.verb) for real this time." : "The event list below will show when Latch would \(model.action.verb).")")
                    } else {
                        Text("This setting falls between your desk signal and the sustained weaker part of your walk. Save it, then repeat the walk to check the result.")
                        Text("Saving keeps your current delays: \(Int(model.engine.configuration.settings.weakSignalDelay)) seconds for weak signal and \(Int(model.engine.configuration.settings.missingSignalDelay)) seconds for missing signal.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        if !model.engine.calibrationSaved {
                            Button("Use this setting") { model.useCalibration() }.buttonStyle(.borderedProminent)
                        }
                        Button("Start over") { model.engine.cancelCalibration() }
                    }
                case .failed(let message):
                    Text("Let’s try again").font(.headline)
                    Text(message)
                    Text("No suggested setting was applied.").font(.caption).foregroundStyle(.secondary)
                    Button("Back to setup") { model.engine.cancelCalibration() }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }

    private func measurement(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(Int(value)) dBm").font(.headline.monospacedDigit())
        }
    }
}

struct SignalSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Walk-away signal level").font(.headline)
                Text("Adjust this anytime after your signal test. A higher level, such as -60 instead of -75 dBm, triggers sooner. A lower level lets you move farther away. Signal strength does not map to a fixed distance.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Trigger below \(Int(model.threshold)) dBm")
                        .monospacedDigit().frame(width: 180, alignment: .leading)
                    Slider(value: $model.threshold, in: -100 ... -20, step: 1)
                        .accessibilityLabel("Walk-away signal level")
                        .accessibilityValue("\(Int(model.threshold)) dBm")
                }
                .disabled(!model.engine.canAdjustSignal)
                HStack {
                    Button("Save signal level") { model.engine.setThreshold(model.threshold) }
                        .disabled(!model.engine.canAdjustSignal || model.threshold == model.engine.configuration.settings.threshold)
                    Text("Saved: \(Int(model.engine.configuration.settings.threshold)) dBm")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text("Saving keeps your delays. To check the level without running an action, set “When I walk away” to Do Nothing and try another walk.")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
    }
}

struct SignalHistoryView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Signal history").font(.headline)
            if model.live.history.points.isEmpty {
                ContentUnavailableView("Waiting for Watch readings", systemImage: "waveform.path",
                                       description: Text("Your signal and action previews will appear here."))
                    .frame(height: 150)
            } else {
                Chart {
                    ForEach(model.live.history.points.filter { $0.date >= model.live.date.addingTimeInterval(-180) }) { point in
                        LineMark(x: .value("Time", point.date), y: .value("Signal", point.rssi),
                                 series: .value("Segment", point.segment))
                            .foregroundStyle(.teal)
                    }
                    RuleMark(y: .value("Saved threshold", model.engine.configuration.settings.threshold))
                        .foregroundStyle(.orange).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    ForEach(model.live.history.previews.filter { $0.date >= model.live.date.addingTimeInterval(-180) }) { event in
                        RuleMark(x: .value("Action preview", event.date))
                            .foregroundStyle(.orange.opacity(0.6))
                    }
                }
                .chartXScale(domain: model.live.date.addingTimeInterval(-180) ... model.live.date)
                .chartYScale(domain: -127 ... -1)
                .chartPlotStyle { plot in plot.clipped() }
                .chartXAxis { AxisMarks(values: .stride(by: .minute)) { _ in
                    AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute())
                } }
                .frame(height: 150)
                .accessibilityLabel("Recent Watch signal. Saved threshold \(Int(model.engine.configuration.settings.threshold)) decibels.")
            }
            Text("Higher means a stronger signal. The dashed line is your saved setting. Orange vertical lines mark action previews. Gaps mean no fresh readings.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Action previews").font(.headline)
            if model.live.history.previews.isEmpty {
                Text("No action previews yet. After saving a setting, return nearby to rearm, then try another walk.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.live.history.previews.prefix(5)) { event in
                HStack(alignment: .top) {
                    Image(systemName: model.action.symbolName).foregroundStyle(.orange)
                    Text(model.action.previewTitle(event.reason))
                    Spacer()
                    Text(event.date, style: .time).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Text("Recent history is kept while Latch is open. Saving a signal level clears earlier preview events so you can test it afresh.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
