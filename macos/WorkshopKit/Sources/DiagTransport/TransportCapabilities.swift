import Foundation

public enum SupportLevel: String, Sendable, Codable { case yes, slow, experimental, unreliable, forbidden, no }

public struct TransportCapabilities: Sendable, Equatable {
    public var obd: SupportLevel
    public var mode22: SupportLevel
    public var moduleScan: SupportLevel
    public var hiddenFeatureRead: SupportLevel
    public var codingWrite: SupportLevel
    /// Estimated sampling rate.
    public var samplingHz: ClosedRange<Int>

    public static let elmClone = TransportCapabilities(obd: .yes, mode22: .unreliable, moduleScan: .unreliable, hiddenFeatureRead: .no, codingWrite: .forbidden, samplingHz: 4...10)
    /// OBDLink / vLinker.
    public static let elmPro = TransportCapabilities(obd: .yes, mode22: .yes, moduleScan: .slow, hiddenFeatureRead: .experimental, codingWrite: .experimental, samplingHz: 10...20)
    public static let enet = TransportCapabilities(obd: .yes, mode22: .yes, moduleScan: .yes, hiddenFeatureRead: .yes, codingWrite: .yes, samplingHz: 50...100)
}

public struct AdapterIdentity: Sendable, Equatable {
    /// ATI reply.
    public var ati: String
    /// STI reply; only STN chips (OBDLink) and compatibles answer it.
    public var sti: String?
    /// ATRV reply in volts.
    public var voltage: Double?
    public var name: String

    public var capabilities: TransportCapabilities {
        let text = [name, ati, sti ?? ""].joined(separator: " ").uppercased()
        let pro = sti != nil || ["VLINK", "V-LINK", "OBDLINK", "STN"].contains { text.contains($0) }
        return pro ? .elmPro : .elmClone
    }
}
