import CoreBluetooth
import Foundation
import UnlockerCore

// Core Bluetooth invokes these delegates on the explicitly selected main queue.
@MainActor
public final class BluetoothMonitor: NSObject, SignalSource, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    public var onSample: ((UUID, Double, TimeInterval) -> Void)?
    public var onDevices: (([NearbyDevice]) -> Void)?
    public var onProblem: ((String?) -> Void)?
    public var onEvent: ((String, String) -> Void)?
    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var devices: [UUID: NearbyDevice] = [:]
    private var deviceOrder: [UUID] = []
    private var target: UUID?
    private var passive = false
    private var monitoring = false
    private var discovering = false
    private var connection = ConnectionPolicy()

    public override init() { super.init() }

    public func startDiscovery() {
        devices = devices.filter { $0.key == target }
        peripherals = peripherals.filter { $0.key == target }
        deviceOrder = deviceOrder.filter { $0 == target }
        discovering = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else { updateScan() }
    }

    public func stopDiscovery() {
        discovering = false
        updateScan()
    }

    public func select(_ id: UUID?, passive: Bool) {
        if let target, let old = peripherals[target], old.state != .disconnected {
            central?.cancelPeripheralConnection(old)
        }
        target = id
        self.passive = passive
        connection.reset()
        if central == nil, id != nil { central = CBCentralManager(delegate: self, queue: .main) }
        updateScan()
        tick()
    }

    public func setMonitoring(_ enabled: Bool) {
        guard monitoring != enabled else { return }
        monitoring = enabled
        if !enabled, let target, let peripheral = peripherals[target], peripheral.state != .disconnected {
            central?.cancelPeripheralConnection(peripheral)
        }
        connection.reset()
        updateScan()
    }

    public func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        onDevices?(deviceOrder.compactMap { devices[$0] })
        guard monitoring, !passive, let target, central?.state == .poweredOn else { return }
        if peripherals[target] == nil {
            if let restored = central.retrievePeripherals(withIdentifiers: [target]).first {
                peripherals[target] = restored
                restored.delegate = self
            }
        }
        guard let peripheral = peripherals[target] else { return }
        guard let link = peripheral.link, let command = connection.next(link: link, at: now) else { return }
        switch command {
        case .connect:
            peripheral.delegate = self
            central.connect(peripheral)
            onEvent?("connecting", target.uuidString)
        case .readSignal:
            peripheral.readRSSI()
        case .restartConnection:
            onEvent?("connectionRestarted", target.uuidString)
            central.cancelPeripheralConnection(peripheral)
        case .dropSilentConnection:
            onEvent?("rssiTimeout", target.uuidString)
            central.cancelPeripheralConnection(peripheral)
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let message: String
        switch central.state {
        case .poweredOn: message = "Bluetooth ready"
        case .poweredOff: message = "Bluetooth is off"
        case .unauthorized: message = "Bluetooth access is off. Turn on Latch in System Settings, under Privacy & Security"
        case .unsupported: message = "This Mac can’t use Bluetooth LE"
        case .resetting: message = "Bluetooth is restarting"
        default: message = "Waiting for Bluetooth"
        }
        onProblem?(central.state == .poweredOn ? nil : message)
        onEvent?("bluetoothState", message)
        if central.state != .poweredOn { connection.reset() }
        updateScan()
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let now = ProcessInfo.processInfo.systemUptime
        guard discovering || peripheral.identifier == target else { return }
        if devices[peripheral.identifier] == nil { deviceOrder.append(peripheral.identifier) }
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? "Unnamed device"
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        devices[peripheral.identifier] = NearbyDevice(id: peripheral.identifier, name: name, rssi: RSSI.intValue, lastSeen: now)
        if peripheral.identifier == target, passive, monitoring {
            onSample?(peripheral.identifier, RSSI.doubleValue, now)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == target, monitoring, !passive else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        onEvent?("connected", peripheral.identifier.uuidString)
        connection.reset()
        updateScan()
        tick()
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral, error: error)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral, error: error)
    }

    private func connectionEnded(_ peripheral: CBPeripheral, error: Error?) {
        onEvent?("disconnected", "\(peripheral.identifier): \(error?.localizedDescription ?? "closed")")
        guard peripheral.identifier == target else { return }
        connection.connectionEnded(at: ProcessInfo.processInfo.systemUptime)
        updateScan()
    }

    public func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard peripheral.identifier == target, monitoring, !passive else { return }
        connection.signalRead()
        if let error {
            onEvent?("rssiError", error.localizedDescription)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if devices[peripheral.identifier] == nil { deviceOrder.append(peripheral.identifier) }
        devices[peripheral.identifier] = NearbyDevice(id: peripheral.identifier, name: peripheral.name ?? "Selected Watch",
                                                     rssi: RSSI.intValue, lastSeen: now)
        onSample?(peripheral.identifier, RSSI.doubleValue, now)
    }

    private func updateScan() {
        guard central?.state == .poweredOn else { return }
        let link = target.flatMap { peripherals[$0]?.link } ?? .disconnected
        if ConnectionPolicy.needsScan(discovering: discovering, monitoring: monitoring && target != nil,
                                      passive: passive, link: link) {
            if !central.isScanning {
                central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            }
        } else { central.stopScan() }
    }
}

private extension CBPeripheral {
    var link: ConnectionPolicy.Link? {
        switch state {
        case .disconnected: .disconnected
        case .connecting: .connecting
        case .connected: .connected
        case .disconnecting: nil
        @unknown default: nil
        }
    }
}
