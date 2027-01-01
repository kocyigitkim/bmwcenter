import Foundation
@preconcurrency import IOBluetooth

private final class RFCOMMReceiver: NSObject, IOBluetoothRFCOMMChannelDelegate, Sendable {
    let output: AsyncStream<Data>.Continuation
    init(_ output: AsyncStream<Data>.Continuation) { self.output = output }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        output.yield(Data(bytes: dataPointer, count: dataLength))
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) { output.finish() }
}

/// Classic Bluetooth SPP fallback for paired adapters that get no `/dev/cu.*` node.
@MainActor
public final class RFCOMMLink: ByteLink {
    private let address: String
    private var channel: IOBluetoothRFCOMMChannel?
    private var receiver: RFCOMMReceiver?
    public private(set) var name: String
    public let lineEnding = "\r"

    public init(address: String) {
        self.address = address
        name = address
    }

    public static func pairedDevices() -> [DiscoveredDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).compactMap { d in
            d.addressString.map { DiscoveredDevice(id: $0, name: d.name ?? $0) }
        }
    }

    public func open() async throws -> AsyncStream<Data> {
        await close()
        guard let device = IOBluetoothDevice(addressString: address) else { throw LinkError.notFound }
        name = device.name ?? address
        let serialPort = IOBluetoothSDPUUID(uuid16: 0x1101)
        var record = device.getServiceRecord(for: serialPort)
        if record == nil {
            device.performSDPQuery(nil)
            for _ in 0..<50 where record == nil {
                try await Task.sleep(for: .milliseconds(100))
                record = device.getServiceRecord(for: serialPort)
            }
        }
        var id: BluetoothRFCOMMChannelID = 1
        _ = record?.getRFCOMMChannelID(&id)
        let (stream, output) = AsyncStream.makeStream(of: Data.self)
        let receiver = RFCOMMReceiver(output)
        var opened: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelSync(&opened, withChannelID: id, delegate: receiver)
        guard status == kIOReturnSuccess, let opened else { throw LinkError.io("RFCOMM open failed (\(status))") }
        channel = opened
        self.receiver = receiver
        return stream
    }

    public func write(_ data: Data) async throws {
        guard let channel, channel.isOpen() else { throw LinkError.disconnected }
        var bytes = [UInt8](data)
        let status = channel.writeSync(&bytes, length: UInt16(bytes.count))
        guard status == kIOReturnSuccess else { throw LinkError.io("RFCOMM write failed (\(status))") }
    }

    public func close() async {
        _ = channel?.close()
        channel = nil
        receiver?.output.finish()
        receiver = nil
    }
}
