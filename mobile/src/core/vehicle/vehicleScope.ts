import { and, eq, isNull, or, type SQL } from "drizzle-orm";
import type { AnySQLiteColumn } from "drizzle-orm/sqlite-core";
import { activeVehicleId, activeVehicleAdoptsOrphans } from "./useGarage";

/** Rows owned by the active vehicle; unowned rows count for the placeholder car. */
export function ownedByActiveVehicle(column: AnySQLiteColumn, extra?: SQL): SQL | undefined {
  const id = activeVehicleId();
  const own = id
    ? activeVehicleAdoptsOrphans()
      ? or(eq(column, id), isNull(column))
      : eq(column, id)
    : undefined;
  return extra && own ? and(extra, own) : (extra ?? own);
}
