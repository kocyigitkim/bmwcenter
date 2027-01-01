public enum ELM327Commands {
    public static let reset = "ATZ"
    public static let echoOff = "ATE0"
    public static let linefeedOff = "ATL0"
    public static let spacesOff = "ATS0"
    public static let headersOff = "ATH0"
    public static let adaptiveTiming = "ATAT1"
    public static let autoProtocol = "ATSP0"
    public static let supportedPIDs00 = "0100"
    public static let supportedPIDs20 = "0120"
    public static let supportedPIDs40 = "0140"
    public static let readDTCs = "03"
    public static let readPendingDTCs = "07"
    public static let readPermanentDTCs = "0A"
    public static let clearDTCs = "04"
    public static func mode01(_ pid: Int) -> String { "01" + hexString(pid, width: 2) }
    /// ISO-TP header targeting DME.
    public static let headerDME = "ATSH7E0"
    public static let protocolCAN11_500 = "ATSP6"
    /// BMW F30/N13 MEVD1725 oil temperature (Mode 22 DID 0xD3B0).
    public static let bmwOilTempMode22 = "22D3B0"

    public struct InitStep: Sendable {
        public let command: String
        public let delayAfterMs: Int
    }

    /// ATS0 omitted: some clones mis-handle spaced replies when disabled early.
    public static let initSequence: [InitStep] = [
        .init(command: reset, delayAfterMs: 1500),
        .init(command: echoOff, delayAfterMs: 200),
        .init(command: linefeedOff, delayAfterMs: 200),
        .init(command: headersOff, delayAfterMs: 200),
        .init(command: adaptiveTiming, delayAfterMs: 200),
        .init(command: autoProtocol, delayAfterMs: 500),
        .init(command: supportedPIDs00, delayAfterMs: 400),
    ]
}
