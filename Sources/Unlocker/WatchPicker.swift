import SwiftUI
import UnlockerCore

struct WatchPicker: View {
    let model: AppModel
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var matches: [NearbyDevice] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.live.devices.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.uuidString.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose your Watch").font(.title3.bold())
            Text("Move your Watch closer, then farther away. The bars that change with it are yours. A name alone doesn’t prove it.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Search by name or device ID", text: $search).textFieldStyle(.roundedBorder)
            List(matches) { row($0) }
                .listStyle(.bordered).alternatingRowBackgrounds()
                .overlay { if matches.isEmpty { placeholder } }
            HStack {
                Button("Scan Again") { model.engine.scan() }.disabled(model.engine.scanning)
                if model.engine.scanning { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460, height: 440)
        .onAppear { model.engine.scan() }
    }

    private func row(_ device: NearbyDevice) -> some View {
        let isSelected = device.id == model.engine.selectedID
        let isStale = model.live.uptime - device.lastSeen > 60
        return HStack(spacing: 12) {
            VStack(alignment: .leading) {
                Text(device.name).lineLimit(1)
                Text(device.id.uuidString).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "cellularbars", variableValue: isStale ? 0 : Double(device.rssi + 100) / 60)
                .accessibilityLabel(isStale ? "Not seen lately" : "Signal \(device.rssi) dBm")
            Button(isSelected ? "Selected" : "Select") {
                model.engine.select(device)
                dismiss()
            }
            .disabled(!model.engine.canSave || isStale || isSelected)
        }
        .padding(.vertical, 4)
    }

    private var placeholder: some View {
        Text(model.engine.signalSourceProblem ?? (search.isEmpty ? "Looking for devices…" : "No matching devices"))
            .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
    }
}
