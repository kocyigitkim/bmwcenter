import { storage, useAppSettings } from "../settings/appSettings";
import { sqlite } from "../storage/db";
import { publishWidgetState } from "../widget/widgetPublisher";
import { prepareScopeChange, setScope } from "./scope";

const CLEANUP_DONE_KEY = "cleanup.simulatedLegacy.done";

const TELEMETRY_TABLES = [
  "trips",
  "trip_samples",
  "driving_events",
  "trip_diagnostic_events",
  "trip_mode22_samples",
  "dtc_records",
  "crank_records",
  "accel_records",
  "calibration_samples",
  "baseline_metrics",
  "protection_events",
  "thermal_events",
  "maintenance_ledger",
  "challenge_progress",
  "badge_awards",
  "streak_state",
] as const;

/** Startup: simulation follows the stored setting. */
export function initSimulationScope(): void {
  setScope({ simulated: useAppSettings.getState().useMockAdapter });
}

/** The settings switch. In-flight work lands in the store it belongs to first. */
export async function setSimulatedAdapter(on: boolean): Promise<void> {
  await prepareScopeChange();
  useAppSettings.getState().set("useMockAdapter", on);
  setScope({ simulated: on });
  if (!on) publishWidgetState(Date.now(), true).catch(() => undefined);
}

/** A real adapter has never connected on this phone, so all telemetry on it
 * came from the simulator. */
export function legacySimulatedDataRemovable(): boolean {
  if (useAppSettings.getState().lastAdapterId != null || storage.getString(CLEANUP_DONE_KEY) != null) return false;
  try {
    return (sqlite.getFirstSync<{ c: number }>("SELECT COUNT(*) AS c FROM trips;")?.c ?? 0) > 0;
  } catch {
    return false;
  }
}

/** Opt-in, confirmed by the caller. Never touches refuels, maintenance or vehicles. */
export function removeLegacySimulatedData(): void {
  if (!legacySimulatedDataRemovable()) return;
  sqlite.withTransactionSync(() => {
    for (const table of TELEMETRY_TABLES) sqlite.execSync(`DELETE FROM ${table};`);
    sqlite.execSync("UPDATE vehicle_profiles SET odometer_km = 0;");
  });
  const prefixes = ["health.lastReadiness", "speedCal.samples", "fuelCal.lastEvaluatedPairId"];
  for (const key of storage.getAllKeys()) {
    if (prefixes.some((p) => key.startsWith(p))) storage.remove(key);
    else if (/^settings\.(vehicle\.[^.]+\.)?(fuelCalibrationFactor|speedCalibrationFactor)$/.test(key)) storage.set(key, "1");
    else if (/^settings\.(vehicle\.[^.]+\.)?lastParking(Latitude|Longitude|PlaceName)$/.test(key)) storage.set(key, "null");
  }
  storage.set(CLEANUP_DONE_KEY, "1");
  useAppSettings.getState().reload();
}

