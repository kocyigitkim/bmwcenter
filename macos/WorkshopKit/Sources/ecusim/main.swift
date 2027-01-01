import ECUSimCore
import Foundation

let usage = """
ecusim - simulated BMW for development
  --host ADDR              bind address (default 127.0.0.1; 0.0.0.0 exposes it to the network)
  --hsfz-port N            HSFZ TCP (default 6801)
  --discovery-port N       HSFZ UDP discovery (default 6811)
  --elm-port N             ELM327 TCP (default 35000)
  --pending N              0x78 replies before a write/routine answers (default 1)
  --fault-disconnect N     drop the connection at the Nth diagnostic request
  --fault-wrong-readback   first write of each DID is stored corrupted
  --fault-low-voltage      11.8 V, writes refused with NRC 0x93
  --fault-ignition-off     OBD silent, as with the ignition off
  --fault-flash-interrupt N  drop the connection at the Nth 0x36 block
  --fault-flash-crc        flash checkMemory always fails
  --twin PATH              digital twin: ECUs, identifiers and coding blocks from a real-car snapshot JSON
                           (docs/arac-okuma-verileri.json); blocks 0x3000-0x30FF writable, coding version 1.0.0
  --require-security       0x2E needs 0x27 (key = inverted seed)
"""

var host = "127.0.0.1"
var ports: [String: UInt16] = ["--hsfz-port": 6801, "--discovery-port": 6811, "--elm-port": 35000]
var pending = 1
var faults = SimFaults()
var twinPath: String?
var arguments = Array(CommandLine.arguments.dropFirst())

func fail() -> Never {
    print(usage)
    exit(2)
}
@MainActor func value() -> String {
    guard !arguments.isEmpty else { fail() }
    return arguments.removeFirst()
}
@MainActor func number<T: FixedWidthInteger>() -> T {
    guard let n = T(value()) else { fail() }
    return n
}

while !arguments.isEmpty {
    let flag = arguments.removeFirst()
    switch flag {
    case "--host": host = value()
    case "--hsfz-port", "--discovery-port", "--elm-port": ports[flag] = number()
    case "--pending": pending = max(0, number() as Int)
    case "--twin": twinPath = value()
    case "--fault-disconnect": faults.disconnectAfter = number()
    case "--fault-wrong-readback": faults.wrongReadBack = true
    case "--fault-low-voltage": faults.lowVoltage = true
    case "--fault-ignition-off": faults.ignitionOff = true
    case "--fault-flash-interrupt": faults.flashInterruptAt = number()
    case "--fault-flash-crc": faults.flashCRCError = true
    case "--require-security": faults.requireSecurity = true
    case "--help", "-h":
        print(usage)
        exit(0)
    default: fail()
    }
}

var twin: [SimECU]?
if let twinPath {
    do { twin = try TwinCar.ecus(from: Data(contentsOf: URL(fileURLWithPath: twinPath))) } catch {
        print("ecusim: cannot load twin \(twinPath): \(error)")
        exit(1)
    }
}
let simulator = ECUSimulator(faults: faults, pendingCount: pending, twin: twin)
let hsfz = HSFZServer(simulator: simulator, host: host)
let elm = ELMServer(simulator: simulator, host: host)
do {
    let bound = try await hsfz.start(port: ports["--hsfz-port"]!, discoveryPort: ports["--discovery-port"]!)
    let elmPort = try await elm.start(port: ports["--elm-port"]!)
    print("ecusim on \(host): HSFZ tcp \(bound.tcp), discovery udp \(bound.udp), ELM327 tcp \(elmPort). VIN \(ECUSimulator.vin)")
    fflush(stdout)
} catch {
    print("ecusim: \(error)")
    exit(1)
}
while true { try await Task.sleep(for: .seconds(3600)) }
