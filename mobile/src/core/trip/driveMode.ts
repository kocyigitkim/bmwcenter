import type { TripRecorderState } from "./tripRecorder";
import type { ActiveAlert } from "../alerts/alertTypes";

/** True only when a trip starts fresh, not when it resumes from a pause. */
export function shouldAutoOpenDriveMode(
  prev: TripRecorderState["kind"],
  next: TripRecorderState["kind"],
  enabled: boolean,
): boolean {
  return enabled && next === "recording" && prev !== "recording" && prev !== "paused";
}

/** The one alert worth showing on the driving screen: critical first, then warning. */
export function pickDriveAlert(alerts: ActiveAlert[]): ActiveAlert | undefined {
  return alerts.find((a) => a.severity === "critical") ?? alerts.find((a) => a.severity === "warning");
}
