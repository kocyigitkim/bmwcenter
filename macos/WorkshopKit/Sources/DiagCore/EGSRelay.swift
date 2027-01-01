import Foundation

/// Engine data read through the transmission control unit (0x18), over ENET where the DME is silent.
public enum EGSRelay {
    public static let dids: [UInt16] = [0xDA34, 0xDA26, 0xDA25, 0xDA12, 0xDA2C, 0xDA33, 0xDA2E]

    private static func s16(_ b: [UInt8]) -> Double? { b.count >= 2 ? Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) : nil }

    /// DA34 rpm; DA26/DA25/DA12 degC; DA2C %; DA33 V; DA2E gear (-1 R, 0 N/P, 1...8).
    public static func decode(_ did: UInt16, _ b: [UInt8]) -> Double? {
        switch did {
        case 0xDA34: return b.count >= 2 ? Double(UInt16(b[0]) << 8 | UInt16(b[1])) : nil
        case 0xDA26, 0xDA25, 0xDA12: return s16(b).map { $0 - 48 }
        case 0xDA2C: return s16(b)
        case 0xDA33: return s16(b).map { $0 * 25 / 1000 }
        case 0xDA2E:
            guard let a = b.first else { return nil }
            switch a { case 1: return -1; case 0, 2: return 0; case 3...9: return Double(a - 2); case 0x10: return 8; default: return nil }
        default: return nil
        }
    }

    public static func encode(_ did: UInt16, _ v: Double) -> [UInt8] {
        func word(_ x: Double) -> [UInt8] { let u = UInt16(bitPattern: Int16(max(-32768, min(32767, x.rounded())))); return [UInt8(u >> 8), UInt8(u & 0xFF)] }
        switch did {
        case 0xDA34: return word(v)
        case 0xDA26, 0xDA25, 0xDA12: return word(v + 48)
        case 0xDA2C: return word(v)
        case 0xDA33: return word(v * 1000 / 25)
        case 0xDA2E:
            let g = Int(v)
            return g < 0 ? [1, 1] : g == 0 ? [2, 2] : [g == 8 ? 0x10 : UInt8(min(g, 7) + 2), 3]
        default: return []
        }
    }
}
