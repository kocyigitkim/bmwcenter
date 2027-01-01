import DiagCore
import DiagTransport
import Foundation

/// Hard limits. Neither a recipe nor the user can override them.
public enum CodingDenyList {
    /// Flashing: RequestDownload, RequestUpload, TransferData, TransferExit, RequestFileTransfer.
    public static let services: Set<UInt8> = [0x34, 0x35, 0x36, 0x37, 0x38]
    static let kombi: UInt8 = 0x60
    /// KOMBI mileage candidates (UNVERIFIED); also outside the writable range below.
    static let kombiMileage: [ClosedRange<UInt16>] = [0x1000...0x10FF, 0x2000...0x2FFF, 0xD100...0xD1FF]
    /// Immobilizer, key, ISN and odometer wording in a recipe entry.
    private static let words = ["immobil", "odomet", "mileage", "kilomet", "anahtar", "şasi no"]
    private static let exactWords: Set<String> = ["immo", "isn", "ews", "cas", "key", "keys", "km"]

    /// Nil when the entry may be written. Only coding block DIDs are writable at all,
    /// which excludes identification, mileage and immobilizer data elsewhere.
    public static func reason(_ entry: Recipe.Entry) -> String? {
        if entry.ecuAddress == kombi && kombiMileage.contains(where: { $0.contains(entry.didNumber) }) { return "KOMBI mileage DID" }
        if !BMWDID.writableCodingBlocks.contains(entry.didNumber) { return "DID outside the coding block range" }
        let text = ([entry.id] + entry.label.values + entry.values.flatMap { $0.label.values }).joined(separator: " ").lowercased()
        // "km/h" is a speed unit, not mileage.
        let tokens = text.replacingOccurrences(of: "km/h", with: "").split { !$0.isLetter }.map(String.init)
        if words.contains(where: { text.contains($0) }) || tokens.contains(where: exactWords.contains) { return "immobilizer, key, ISN or mileage data" }
        if let routine = entry.routine {
            // 0x02xx programming and 0xFFxx erase/check routines belong to flashing.
            guard let id = UInt16(routine, radix: 16), id >> 8 != 0x02, id >> 8 != 0xFF else { return "forbidden routine" }
        }
        return nil
    }
}

public enum CodingLock: Sendable, Equatable {
    /// This version writes to the simulator only.
    case realCarDisabled
    case recipeNotSimulatorVerified
    case adapter
    /// Model year 2020+ (signed coding, secure gateway) or unknown.
    case signedCoding
    case lowVoltage(Double)
    /// The engine ECU does not report its voltage.
    case ignitionOff

    public static let minimumVoltage = 12.5

    public static func evaluate(simulator: Bool, recipeVerified: Bool, capabilities: TransportCapabilities, vin: String, voltage: Double?) -> [CodingLock] {
        var locks: [CodingLock] = []
        if !simulator { locks.append(.realCarDisabled) }
        if !simulator && !recipeVerified { locks.append(.recipeNotSimulatorVerified) }
        if capabilities.codingWrite == .forbidden || capabilities.codingWrite == .no { locks.append(.adapter) }
        if (VINDecoder.decode(vin)?.modelYear).map({ $0 >= 2020 }) ?? true { locks.append(.signedCoding) }
        if let voltage {
            if voltage < minimumVoltage { locks.append(.lowVoltage(voltage)) }
        } else {
            locks.append(.ignitionOff)
        }
        return locks
    }
}

/// The simulator is recognised only when all three hold: the connection goes to a loopback
/// address, the gateway answers the ecusim marker DID, and the VIN is the simulator's.
public enum SimulatorIdentity {
    public static let markerDID: UInt16 = 0xFDEC
    public static let marker = Array("BMWWORKSHOP-ECUSIM".utf8)
    public static let loopbackHosts: Set<String> = ["127.0.0.1", "::1", "localhost"]
    static let gateway: UInt8 = 0x10

    /// `host`: the TCP host of the connection; nil for serial, Bluetooth and mock links.
    static func matches(channel: any DiagChannel, host: String?, timeout: TimeInterval) async -> Bool {
        guard let host, loopbackHosts.contains(host) else { return false }
        let zgw = UdsClient(channel: channel, ecu: gateway, timeout: timeout)
        guard let answer = try? await zgw.readData(markerDID), answer == marker,
              let vin = try? await zgw.readData(BMWDID.vin) else { return false }
        return vin == Array(MockTransport.vin.utf8)
    }
}
