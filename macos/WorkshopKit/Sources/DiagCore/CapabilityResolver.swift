public enum VehicleFeature: String, Sendable, CaseIterable {
    case liveDashboard, dtcRead, dtcClear, freezeFrame, emissionsReadiness, extendedEngineData
}

public enum CapabilityState: String, Sendable { case supported, unsupported, unknown }

public struct CapabilityReason: Sendable, Equatable {
    public var feature: VehicleFeature
    public var state: CapabilityState
    /// Plain text, or an i18n key (`capability.m22.*`).
    public var detail: String?
    public var detailParams: [String: String]?
}

public enum CapabilityResolver {
    public static func resolve(_ feature: VehicleFeature, hasGenericOBD: Bool, vehiclePlatform: String, mode22: Mode22Status? = nil) -> CapabilityReason {
        func reason(_ state: CapabilityState, _ detail: String? = nil, _ params: [String: String]? = nil) -> CapabilityReason {
            CapabilityReason(feature: feature, state: state, detail: detail, detailParams: params)
        }
        let generic = hasGenericOBD ? reason(.supported) : reason(.unknown, "No supported-PID data yet for this session")
        guard feature == .extendedEngineData else { return generic }
        if vehiclePlatform == "universal" { return reason(.unsupported, "capability.m22.universal") }
        guard let mode22 else { return generic }
        switch mode22.state {
        case .ok: return reason(.supported, "capability.m22.ok", ["mode": mode22.addressing?.rawValue ?? ""])
        case .noReply: return reason(.unsupported, "capability.m22.noReply")
        case .negative: return reason(.unsupported, "capability.m22.negative", ["nrc": hexString(mode22.nrc ?? 0, width: 2)])
        case .adapterUnsupported: return reason(.unsupported, "capability.m22.adapter")
        case .protocolMismatch: return reason(.unsupported, "capability.m22.protocol")
        case .idle: return reason(.unknown, "capability.m22.waiting")
        }
    }

    public static func resolveAll(hasGenericOBD: Bool, vehiclePlatform: String, mode22: Mode22Status? = nil) -> [CapabilityReason] {
        VehicleFeature.allCases.map { resolve($0, hasGenericOBD: hasGenericOBD, vehiclePlatform: vehiclePlatform, mode22: mode22) }
    }
}
