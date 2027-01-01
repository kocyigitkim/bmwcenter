import { storage, migrateLegacyVehicleSettings } from "../settings/appSettings";
import { sqlite, VEHICLE_SCOPED_NEW_TABLES } from "../storage/db";
import { scopedKey } from "../storage/scopedStorage";
import type { GarageVehicle } from "./vehicleRepository";

const FLAG = "migration.vehicleScope.v1";
const SHARED_KEYS = ["health.lastReadiness", "speedCal.samples", "fuelCal.lastEvaluatedPairId"];

/**
 * Hands the data that was global before multi-vehicle support to the vehicle
 * that was active. Only copies and assigns, only where nothing is set yet, and
 * keeps the legacy keys, so a repeat or half-finished run is harmless.
 */
export async function runVehicleScopeMigration(active: Pick<GarageVehicle, "id" | "isSeeded">): Promise<void> {
  if (storage.getString(FLAG) != null) return;
  migrateLegacyVehicleSettings(active.id);
  for (const base of SHARED_KEYS) {
    const legacy = storage.getString(base);
    const own = scopedKey(base, active.id);
    if (legacy != null && storage.getString(own) == null) storage.set(own, legacy);
  }
  // The placeholder car leaves rows unowned: they already show under it and
  // adopting history moves them.
  if (!active.isSeeded) {
    for (const table of VEHICLE_SCOPED_NEW_TABLES) {
      sqlite.runSync(`UPDATE ${table} SET vehicle_id = ? WHERE vehicle_id IS NULL;`, [active.id]);
    }
  }
  storage.set(FLAG, active.id);
}
