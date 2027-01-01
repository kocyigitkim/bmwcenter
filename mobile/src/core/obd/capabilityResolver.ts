import type { Mode22Status } from "./mode22";

export type VehicleFeature =
  | "liveDashboard"
  | "dtcRead"
  | "dtcClear"
  | "freezeFrame"
  | "emissionsReadiness"
  | "extendedEngineData";

export const ALL_VEHICLE_FEATURES: VehicleFeature[] = [
  "liveDashboard",
  "dtcRead",
  "dtcClear",
  "freezeFrame",
  "emissionsReadiness",
  "extendedEngineData",
];

export type CapabilityState = "supported" | "unsupported" | "unknown";

export interface CapabilityReason {
  feature: VehicleFeature;
  state: CapabilityState;
  /** Plain text, or an i18n key (`capability.m22.*`) the screen translates. */
  detail?: string;
  detailParams?: Record<string, string | number>;
}

export function resolveCapability(
  feature: VehicleFeature,
  hasGenericOBD: boolean,
  vehiclePlatform: string,
  mode22?: Mode22Status
): CapabilityReason {
  switch (feature) {
    case "liveDashboard":
    case "dtcRead":
    case "dtcClear":
    case "freezeFrame":
    case "emissionsReadiness":
      if (hasGenericOBD) return { feature, state: "supported" };
      return { feature, state: "unknown", detail: "No supported-PID data yet for this session" };
    case "extendedEngineData":
      if (vehiclePlatform === "universal") {
        return {
          feature,
          state: "unsupported",
          detail: "capability.m22.universal",
        };
      }
      if (mode22) {
        const detail = (key: string, detailParams?: Record<string, string | number>) => ({ detail: key, detailParams });
        switch (mode22.state) {
          case "ok":
            return { feature, state: "supported", ...detail("capability.m22.ok", { mode: mode22.addressing ?? "" }) };
          case "noReply":
            return { feature, state: "unsupported", ...detail("capability.m22.noReply") };
          case "negative":
            return {
              feature,
              state: "unsupported",
              ...detail("capability.m22.negative", { nrc: (mode22.nrc ?? 0).toString(16).toUpperCase().padStart(2, "0") }),
            };
          case "adapterUnsupported":
            return { feature, state: "unsupported", ...detail("capability.m22.adapter") };
          case "protocol":
            return { feature, state: "unsupported", ...detail("capability.m22.protocol") };
          default:
            return { feature, state: "unknown", ...detail("capability.m22.waiting") };
        }
      }
      if (hasGenericOBD) return { feature, state: "supported" };
      return { feature, state: "unknown", detail: "No supported-PID data yet for this session" };
  }
}

export function resolveAllCapabilities(
  hasGenericOBD: boolean,
  vehiclePlatform: string,
  mode22?: Mode22Status
): CapabilityReason[] {
  return ALL_VEHICLE_FEATURES.map((f) => resolveCapability(f, hasGenericOBD, vehiclePlatform, mode22));
}
