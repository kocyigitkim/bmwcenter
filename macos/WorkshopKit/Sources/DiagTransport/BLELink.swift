@preconcurrency import CoreBluetooth
import Foundation

private enum GATT {
    /// Vgate / vLinker proprietary serial service.
    static var vlinkerService: CBUUID { CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2") }
    static var vlinkerSerial: CBUUID { CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F") }
    static var services: [CBUUID] {
        [vlinkerService] + ["FFF0", "FFE0", "18F0", "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"].map { CBUUID(string: $0) }
    }
    static let nameFilter = ["OBD", "ELM", "VGATE", "VLINK", "V-LINK", "VEEPEAK", "ICAR", "MC-IOS", "MC+"]

    /// (write priority, notify priority) of a characteristic; higher wins.
    static func priority(_ uuid: String) -> (write: Int?, notify: Int?) {
        switch uuid {
        case "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F": (100, 100)
        case "6E400002-B5A3-F393-E0A9-E50E24DCCA9E": (80, nil)
        case "6E400003-B5A3-F393-E0A9-E50E24DCCA9E": (nil, 80)
        case "FFE1": (70, 70)
        case "FFF2": (60, nil)
        case "FFF1": (nil, 60)
        case "2AF1": (20, nil)
        case "2AF0": (nil, 20)
        default: (nil, nil)
        }
    }
}

/// Lists nearby BLE adapters; each element is the full list, strongest first.
public final class BLEScanner: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "workshop.ble.scan")
    private var central: CBCentralManager?
    private var found: [String: DiscoveredDevice] = [:]
    private var output: AsyncStream<[DiscoveredDevice]>.Continuation?

    public func scan() -> AsyncStream<[DiscoveredDevice]> {
        let (stream, output) = AsyncStream.makeStream(of: [DiscoveredDevice].self)
        queue.async { [self] in
            self.output?.finish()
            self.output = output
            found = [:]
            central = CBCentralManager(delegate: self, queue: queue)
        }
        output.onTermination = { [weak self] reason in
            guard case .cancelled = reason else { return }
            self?.stop()
        }
        return stream
    }

    public func stop() {
        queue.async { [self] in
            central?.stopScan()
            central = nil
            output?.finish()
            output = nil
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: central.scanForPeripherals(withServices: nil)
        case .poweredOff, .unauthorized, .unsupported: output?.finish()
        default: break
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let serial = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.contains { GATT.services.contains($0) } == true
        let named = name.map { n in GATT.nameFilter.contains { n.uppercased().contains($0) } } ?? false
        guard named || serial else { return }
        let id = peripheral.identifier.uuidString
        found[id] = DiscoveredDevice(id: id, name: name ?? "OBD Adapter", rssi: RSSI.intValue)
        output?.yield(found.values.sorted { ($0.rssi ?? -999) > ($1.rssi ?? -999) })
    }
}

/// BLE serial link. All mutable state is confined to `queue`.
public final class BLELink: NSObject, ByteLink, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private let id: UUID
    private let queue = DispatchQueue(label: "workshop.ble")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var writePriority = -1
    private var notifyPriority = -1
    private var crlf = false
    private var deviceName = "BLE adapter"
    private var opening: CheckedContinuation<Void, Error>?
    private var output: AsyncStream<Data>.Continuation?
    private var attempt = 0
    private var settling = false

    public init(peripheralID: UUID) { id = peripheralID }

    public var name: String { get async { queue.sync { deviceName } } }
    public var lineEnding: String { get async { queue.sync { crlf ? "\r\n" : "\r" } } }

    public func open() async throws -> AsyncStream<Data> {
        var failure: Error = LinkError.timeout
        for _ in 0..<2 {
            let (stream, output) = AsyncStream.makeStream(of: Data.self)
            do {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    queue.async { [self] in start(cont, output) }
                }
                return stream
            } catch {
                failure = error
                await close()
                if error as? LinkError == .bluetoothUnavailable { break }
                try await Task.sleep(for: .milliseconds(450))
            }
        }
        throw failure
    }

    private func start(_ cont: CheckedContinuation<Void, Error>, _ output: AsyncStream<Data>.Continuation) {
        teardown(.disconnected)
        opening = cont
        self.output = output
        attempt += 1
        let current = attempt
        central = CBCentralManager(delegate: self, queue: queue)
        queue.asyncAfter(deadline: .now() + 18) { [weak self] in
            guard let self, attempt == current, opening != nil else { return }
            teardown(.timeout)
        }
    }

    public func write(_ data: Data) async throws {
        try queue.sync {
            guard let peripheral, let writeChar, peripheral.state == .connected else { throw LinkError.disconnected }
            let type: CBCharacteristicWriteType = writeChar.properties.contains(.write) ? .withResponse : .withoutResponse
            let size = max(20, peripheral.maximumWriteValueLength(for: type))
            for start in stride(from: 0, to: data.count, by: size) {
                peripheral.writeValue(data.subdata(in: start..<min(start + size, data.count)), for: writeChar, type: type)
            }
        }
    }

    public func close() async {
        queue.sync { teardown(.disconnected) }
    }

    private func teardown(_ reason: LinkError) {
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        central?.delegate = nil
        central = nil
        peripheral = nil
        writeChar = nil
        notifyChar = nil
        writePriority = -1
        notifyPriority = -1
        crlf = false
        settling = false
        opening?.resume(throwing: reason)
        opening = nil
        output?.finish()
        output = nil
    }

    private func connect(_ p: CBPeripheral) {
        central?.stopScan()
        peripheral = p
        deviceName = p.name ?? deviceName
        p.delegate = self
        central?.connect(p)
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if let p = central.retrievePeripherals(withIdentifiers: [id]).first {
                connect(p)
            } else {
                central.scanForPeripherals(withServices: nil)
            }
        case .poweredOff, .unauthorized, .unsupported: teardown(.bluetoothUnavailable)
        default: break
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if peripheral.identifier == id { connect(peripheral) }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(GATT.services)
        // Widen discovery if the vLinker serial characteristic is still missing.
        queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, let p = self.peripheral, writePriority < 100 else { return }
            p.discoverServices(nil)
        }
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        teardown(.notFound)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        teardown(.disconnected)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let ordered = (peripheral.services ?? []).sorted { a, _ in a.uuid == GATT.vlinkerService }
        for service in ordered {
            if service.uuid == GATT.vlinkerService {
                peripheral.discoverCharacteristics([GATT.vlinkerSerial], for: service)
            } else if writePriority < 100 {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            let p = GATT.priority(c.uuid.uuidString.uppercased())
            if let w = p.write, w > writePriority {
                writeChar = c
                writePriority = w
            }
            if let n = p.notify, n > notifyPriority {
                notifyChar = c
                notifyPriority = n
                peripheral.setNotifyValue(true, for: c)
            }
            if c.uuid == GATT.vlinkerSerial { crlf = true }
        }
        readyIfPossible()
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        readyIfPossible()
    }

    private func readyIfPossible() {
        guard !settling, opening != nil, writeChar != nil, notifyChar?.isNotifying == true else { return }
        settling = true
        let current = attempt
        // Let the GATT map settle (a better characteristic may still appear).
        queue.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, attempt == current else { return }
            opening?.resume()
            opening = nil
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == notifyChar, let data = characteristic.value else { return }
        output?.yield(data)
    }
}
