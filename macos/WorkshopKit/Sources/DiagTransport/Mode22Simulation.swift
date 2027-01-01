import DiagCore
import Foundation

/// The simulated drive both Mode 01 and Mode 22 answers are derived from.
public struct DriveState: Sendable {
    public let t, phase, rpm, speedKmh, coolant, load: Double

    public init(elapsedS: Double) {
        t = elapsedS
        phase = elapsedS.truncatingRemainder(dividingBy: 60) / 60
        load = max(0, sin(phase * .pi * 2))
        rpm = (850 + load * 2200).rounded()
        speedKmh = max(0, (sin(phase * .pi * 2 - 0.3) * 90).rounded())
        coolant = min(92, 20 + elapsedS * 0.5)
    }
}

private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }
/// Deterministic wobble, so values look alive and tests stay repeatable.
private func noise(_ did: Int, _ t: Double, _ amp: Double) -> Double {
    (sin(t * 7.3 + Double(did)) * 0.6 + sin(t * 2.1 + Double(did) * 3) * 0.4) * amp
}
private func warm(_ t: Double, _ from: Double, _ to: Double, _ tau: Double) -> Double { from + (to - from) * (1 - exp(-t / tau)) }

public enum Mode22Simulation {
    private static let ambientHpa = 1013.0
    private static func throttlePct(_ s: DriveState) -> Double { (30 + s.load * 150) / 2.55 }
    private static func boostFrac(_ s: DriveState) -> Double { clamp(s.load * ((s.rpm - 1200) / 2000), 0, 1) }
    private static func preThrottle(_ s: DriveState) -> Double { ambientHpa + boostFrac(s) * 1000 + noise(0x4205, s.t, 6) }
    private static func oilHpa(_ s: DriveState) -> Double { 1200 + s.rpm * 0.9 + noise(0x586f, s.t, 25) }
    private static func maf(_ s: DriveState) -> Double { (s.rpm / 1000) * (10 + s.load * 60) + noise(0x4abc, s.t, 1) }
    private static func oilC(_ s: DriveState) -> Double { warm(s.t, 18, 104, 300) }
    private static func gearboxC(_ s: DriveState) -> Double { warm(s.t, 18, 90, 600) }
    private static func battV(_ s: DriveState) -> Double { s.t < 3 ? 12.4 : 14.1 + sin(s.t / 5) * 0.12 }
    private static func manifold(_ s: DriveState) -> Double { 300 + (throttlePct(s) / 100) * (preThrottle(s) - 300) }
    private static func ign(_ did: Int, _ s: DriveState) -> Double { 30 - s.load * 20 - (s.rpm - 850) / 400 + noise(did, s.t, 0.4) }
    private static func knock(_ did: Int, _ s: DriveState) -> Double { 0.3 + s.load * 0.2 + abs(noise(did, s.t, 0.08)) }

    /// The simulated value of a DID in the table's unit; nil for a DID the table does not have.
    public static func value(_ did: Int, _ s: DriveState) -> Double? {
        switch did {
        case 0x4300: s.coolant
        case 0x4402: oilC(s) + noise(0x4402, s.t, 0.3)
        case 0x4425: oilC(s) - 2 + noise(0x4425, s.t, 0.2)
        case 0x586f: oilHpa(s)
        case 0x4201: ambientHpa
        case 0x4436: oilHpa(s) + ambientHpa
        case 0x5862: (oilHpa(s) + 15) / 10
        case 0x5811: 4
        case 0x4205: preThrottle(s)
        case 0x4ab0: ambientHpa + boostFrac(s) * 1000 + (s.load > 0.05 ? 40 : 0)
        case 0x4a2d: manifold(s) + noise(0x4a2d, s.t, 4)
        case 0x580b: manifold(s) + noise(0x580b, s.t, 4)
        case 0x4651: 20 + boostFrac(s) * 60 + noise(0x4651, s.t, 1)
        case 0x4aab: 20 + boostFrac(s) * 60 + noise(0x4aab, s.t, 1.5)
        case 0x4abc: maf(s)
        case 0x58ef: 5 + s.load * 12 + (s.rpm / 6000) * 3 + noise(0x58ef, s.t, 0.1)
        case 0x5837: 5 + s.load * 12 + (s.rpm / 6000) * 3 + 0.2
        case 0x58f3: 500 + s.load * 60 + noise(0x58f3, s.t, 4)
        case 0x4521: maf(s) / 14.7
        case 0x583b: max(0, 45 - s.t * 0.002)
        case 0x582c: 1 - s.load * 0.05 + noise(0x582c, s.t, 0.01)
        case 0x4a6c: noise(0x4a6c, s.t, 0.02)
        case 0x4a85: 1 + noise(0x4a85, s.t, 0.01)
        case 0x4a49: ign(0x4a49, s)
        case 0x4a4a: ign(0x4a4a, s)
        case 0x4a4c: ign(0x4a4c, s)
        case 0x4a4d: ign(0x4a4d, s)
        case 0x4a37: knock(0x4a37, s)
        case 0x4a39: knock(0x4a39, s)
        case 0x4a3b: knock(0x4a3b, s)
        case 0x4a3c: knock(0x4a3c, s)
        case 0x4b23: 0
        case 0x4b25: 0
        case 0x4b31: (s.t > 600 ? 1 : 0)
        case 0x4b32: 0
        case 0x4506: 5 + s.load * 25 + s.rpm / 200
        case 0x4507: 3 + s.load * 15 + s.rpm / 400
        case 0x4602: 0.5 + s.load * 8.5
        case 0x5817: 20
        case 0x580f: 20 + boostFrac(s) * 15 + (s.speedKmh / 90) * 3
        case 0x58d5: 22 + boostFrac(s) * 40
        case 0x4ad5: 20 + min(s.coolant - 20, 60) * 0.25
        case 0x5821: 30 + (s.coolant - 20) * 0.5
        case 0x4650: gearboxC(s)
        case 0x582e: gearboxC(s) + noise(0x582e, s.t, 0.5)
        case 0x5854: warm(s.t, 20, 26, 900)
        case 0x460a: battV(s)
        case 0x5853: battV(s) + noise(0x5853, s.t, 0.02)
        case 0x5852: 5 + s.load * 10 + noise(0x5852, s.t, 0.3)
        case 0x4604: 20 + s.load * 25 + noise(0x4604, s.t, 0.5)
        case 0x460f: 80 + 2 * sin(s.t / 300)
        case 0x4807: s.rpm
        case 0x4ab1: s.speedKmh
        case 0x5881: (s.speedKmh < 3 ? 0 : min(6, 1 + floor(s.speedKmh / 18)))
        case 0x5891: 20 + s.load * 230
        case 0x4600: throttlePct(s)
        case 0x480b: throttlePct(s) * 0.95
        case 0x58ea: 40 + (s.coolant - 20) * 1.5
        case 0x587f: (s.coolant > 100 ? (s.coolant - 100) * 10 : 0)
        case 0x4ab4: 123_456 + s.t
        case 0x4409: 65 + noise(0x4409, s.t, 0.6)
        case 0x442c: 65
        case 0x440f: 65 + noise(0x440f, s.t, 0.2)
        case 0x5865: 65
        case 0x5866: 70
        case 0x4405: 2300 + noise(0x4405, s.t, 8)
        case 0x5833: 0
        case 0x4424: 0
        default: nil
        }
    }

    /// Table value -> payload bytes, clamped to what the DID's type and scaling can carry.
    public static func encode(_ did: Int, _ value: Double) -> [UInt8]? {
        guard let r = mode22Table.first(where: { $0.did == did }) else { return nil }
        let bits = 8 * r.size
        let lo = r.signed ? -pow(2, Double(bits - 1)) : 0
        let hi = r.signed ? pow(2, Double(bits - 1)) - 1 : pow(2, Double(bits)) - 1
        var raw = Int(clamp(((value - r.add) / r.mul).rounded(), lo, hi))
        if raw < 0 { raw += 1 << bits }
        return (0..<r.size).map { UInt8(truncatingIfNeeded: raw >> (8 * (r.size - 1 - $0))) }
    }

    public static func bytes(_ did: Int, _ s: DriveState) -> [UInt8]? { value(did, s).flatMap { encode(did, $0) } }
}
