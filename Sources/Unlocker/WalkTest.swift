import SwiftUI
import UnlockerCore

struct WalkTest: View {
    let model: AppModel

    private var engine: MonitorEngine { model.engine }
    private var elapsed: Int { model.live.calibrationElapsed }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepProgress(step: step)
            content
            Spacer(minLength: 0)
            HStack {
                Spacer()
                buttons
            }
        }
        .padding(20)
        .frame(width: 380, height: 260)
    }

    private var step: Int {
        switch engine.calibrationPhase {
        case .idle, .desk, .failed: 1
        case .ready, .walking: 2
        case .review: 3
        }
    }

    @ViewBuilder private var content: some View {
        switch engine.calibrationPhase {
        case .idle:
            EmptyView()
        case .desk:
            heading("Stay at your desk", "Wear your Watch as usual while Latch measures the signal.")
            ProgressView(value: Double(min(10, elapsed)), total: 10)
            Text("\(max(0, 10 - elapsed)) seconds left").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        case .ready:
            heading("Now take a walk", "Press Start, then go to where you want Latch to act. Stay for 15 seconds, then come back.")
        case .walking:
            heading("Now take a walk", "Go to where you want Latch to act. Stay for 15 seconds, then come back. You have two minutes.")
            Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond)).font(.largeTitle.weight(.semibold)).monospacedDigit()
        case .review(let result):
            heading("Here’s your new point", "It sits between your desk and the spot you walked to.")
            SignalStrip(watch: result.deskRSSI, limit: result.threshold, ends: ("Desk", "Away"))
        case .failed(let message):
            heading("Let’s try again", message)
            Text("Your walk-away point hasn’t changed.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        switch engine.calibrationPhase {
        case .idle:
            EmptyView()
        case .desk:
            cancel
        case .ready:
            cancel
            primary("Start") { engine.startCalibrationWalk() }.disabled(!model.live.canCalibrate)
        case .walking:
            cancel
            primary("I’m Back") { engine.finishCalibrationWalk() }.disabled(elapsed < 10)
        case .review:
            cancel
            Button("Try Again") { engine.startCalibration() }.disabled(!model.live.canCalibrate)
            primary("Use This") { engine.useCalibration() }
        case .failed:
            cancel
            primary("Try Again") { engine.startCalibration() }.disabled(!model.live.canCalibrate)
        }
    }

    private var cancel: some View {
        Button("Cancel", role: .cancel) { engine.cancelCalibration() }.keyboardShortcut(.cancelAction)
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title3.bold())
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StepProgress: View {
    let step: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1 ... 3, id: \.self) { index in
                Capsule().fill(index <= step ? AnyShapeStyle(.teal) : AnyShapeStyle(.quaternary)).frame(height: 4)
            }
        }
        .accessibilityElement().accessibilityLabel("Step \(step) of 3")
    }
}
