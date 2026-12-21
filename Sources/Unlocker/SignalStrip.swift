import SwiftUI

struct SignalStrip: View {
    var watch: Double?
    var limit: Double
    var tint = Color.teal
    var ends = (strong: "Strong signal", weak: "Weak")
    var onChange: ((Double) -> Void)?
    @State private var draft: Double?

    private static let range = -100.0 ... -40.0
    private var shownLimit: Double { draft ?? limit }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "laptopcomputer")
                .font(.title2).foregroundStyle(.secondary)
                .frame(height: 30).padding(.top, 20)
            VStack(spacing: 4) {
                GeometryReader { lane(width: $0.size.width) }.frame(height: 50)
                HStack {
                    Text(ends.strong)
                    Spacer()
                    Text(ends.weak)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityRepresentation {
            if onChange == nil {
                Text("Watch signal").accessibilityValue(watch.map { $0 < limit ? "Past the walk-away point" : "Within the walk-away point" } ?? "No signal")
            } else {
                Slider(value: Binding(get: { shownLimit }, set: { onChange?($0.rounded()) }), in: Self.range, step: 1) {
                    Text("Walk-away point")
                }
            }
        }
    }

    private func lane(width: Double) -> some View {
        let line = position(of: shownLimit) * width
        return ZStack(alignment: .topLeading) {
            Text("Walk-away point").font(.caption.weight(.semibold)).fixedSize()
                .position(x: min(max(line, 48), width - 48), y: 7)
            Capsule().fill(.quaternary).frame(height: 6).offset(y: 32)
            Capsule().fill(Color.teal.opacity(0.45)).frame(width: line, height: 6).offset(y: 32)
            Capsule().fill(.primary)
                .frame(width: onChange == nil ? 3 : 8, height: 30)
                .position(x: line, y: 35)
            if let watch {
                Image(systemName: "applewatch").font(.system(size: 15, weight: .medium)).foregroundStyle(.black.opacity(0.75))
                    .frame(width: 30, height: 30).background(tint, in: .circle)
                    .position(x: position(of: watch) * width, y: 35)
                    .animation(.smooth, value: watch)
            }
        }
        .contentShape(.rect)
        .highPriorityGesture(drag(width: width), isEnabled: onChange != nil)
    }

    private func drag(width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { draft = value(at: $0.location.x / width) }
            .onEnded { _ in
                if let draft, draft != limit { onChange?(draft) }
                draft = nil
            }
    }

    private func position(of rssi: Double) -> Double {
        let range = Self.range
        return (range.upperBound - min(max(rssi, range.lowerBound), range.upperBound)) / (range.upperBound - range.lowerBound)
    }

    private func value(at position: Double) -> Double {
        let range = Self.range
        return (range.upperBound - min(max(position, 0), 1) * (range.upperBound - range.lowerBound)).rounded()
    }
}
