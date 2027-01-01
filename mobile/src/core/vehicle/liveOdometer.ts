import { create } from "zustand";
import { useAppSettings } from "../settings/appSettings";
import { isSimulated, onScopeChange, registerBeforeScopeChange } from "../session/scope";
import { metricHistory } from "../metrics/metricHistory";
import type { VehicleSnapshot } from "../obd/vehicleSnapshot";
import type { ConnectionState } from "../obd/obdTransport";
import { useGarage, activeVehicleId } from "./useGarage";
import { vehicleRepository, displayedOdometerKm, type GarageVehicle } from "./vehicleRepository";

export const MAX_GAP_MS = 5000;
export const MAX_SPEED_KMH = 300;
export const FLUSH_KM = 0.1;
export const FLUSH_MS = 30_000;

interface Sample {
  t: number;
  speedKmh: number;
}

/** Trapezoid step between two speed samples; implausible gaps and speeds count as zero. */
export function distanceStepKm(prev: Sample | undefined, next: Sample): number {
  if (!prev) return 0;
  const dt = next.t - prev.t;
  if (!(dt > 0) || dt > MAX_GAP_MS) return 0;
  const a = prev.speedKmh;
  const b = next.speedKmh;
  if (!Number.isFinite(a) || !Number.isFinite(b) || a < 0 || b < 0 || a > MAX_SPEED_KMH || b > MAX_SPEED_KMH) return 0;
  return (((a + b) / 2) * dt) / 3_600_000;
}

export function shouldFlush(pendingKm: number, lastFlushAt: number, now: number): boolean {
  if (!(pendingKm > 0)) return false;
  return pendingKm >= FLUSH_KM || now - lastFlushAt >= FLUSH_MS;
}

export const useLiveOdometer = create<{ vehicleId?: string; pendingKm: number }>(() => ({ pendingKm: 0 }));

let lastSample: Sample | undefined;
let lastFlushAt = 0;
let pending: Promise<void> = Promise.resolve();

export const liveOdometer = {
  onSnapshot(
    snapshot: VehicleSnapshot,
    connection: ConnectionState,
    isRealAdapter: boolean,
    now: number = snapshot.timestamp ?? Date.now()
  ): void {
    if (connection.status !== "connected") {
      lastSample = undefined;
      if (!isSimulated()) void this.flush();
      return;
    }
    const speed = snapshot.speedKmh;
    if (speed == null) return;
    const s = useAppSettings.getState();
    const factor = s.applySpeedCorrection ? s.speedCalibrationFactor : 1;
    const sample = { t: now, speedKmh: speed * factor };
    const step = distanceStepKm(lastSample, sample);
    lastSample = sample;
    if (lastFlushAt === 0) lastFlushAt = now;
    if (step > 0) {
      const id = activeVehicleId();
      // Rounded so idle jitter does not re-render every screen on every sample.
      useLiveOdometer.setState((p) => ({ vehicleId: id, pendingKm: Math.round((p.pendingKm + step) * 1e5) / 1e5 }));
    }
    if (!isSimulated() && isRealAdapter && shouldFlush(useLiveOdometer.getState().pendingKm, lastFlushAt, now)) {
      lastFlushAt = now;
      void this.flush();
    }
  },

  /** Saves the pending km to the vehicle they were driven in. */
  flush(): Promise<void> {
    pending = pending.then(async () => {
      const { vehicleId, pendingKm } = useLiveOdometer.getState();
      if (!vehicleId || !(pendingKm > 0) || isSimulated()) return;
      useLiveOdometer.setState({ pendingKm: 0 });
      try {
        await vehicleRepository.addDistance(vehicleId, pendingKm);
        useGarage.getState().applyDistance(vehicleId, pendingKm);
      } catch {
        useLiveOdometer.setState((p) => ({ pendingKm: p.pendingKm + pendingKm }));
      }
    });
    return pending;
  },

  reset(): void {
    lastSample = undefined;
    lastFlushAt = 0;
    useLiveOdometer.setState({ vehicleId: undefined, pendingKm: 0 });
  },
};

/** Reading shown to the user, including km driven since the last save. */
export function liveOdometerKm(v: GarageVehicle): number {
  const live = useLiveOdometer.getState();
  return displayedOdometerKm(v) + (live.vehicleId === v.id ? live.pendingKm : 0);
}

export function useLiveOdometerKm(v?: GarageVehicle): number | undefined {
  const live = useLiveOdometer();
  if (!v) return undefined;
  return displayedOdometerKm(v) + (live.vehicleId === v.id ? live.pendingKm : 0);
}

/** Manual correction: the entered reading becomes the offset over the distance we counted. */
export async function setOdometerReading(vehicleId: string, enteredKm: number): Promise<void> {
  if (isSimulated()) liveOdometer.reset();
  else await liveOdometer.flush();
  const vehicle = useGarage.getState().vehicles.find((v) => v.id === vehicleId);
  if (!vehicle) return;
  await useGarage.getState().updateVehicle(vehicleId, { odometerOffsetKm: enteredKm - vehicle.odometerKm });
}

registerBeforeScopeChange(() => liveOdometer.flush());
onScopeChange(() => {
  liveOdometer.reset();
  metricHistory.clear();
});
