import { useCallback, useMemo, useState } from "react";
import { useFocusEffect } from "expo-router";
import { useTranslation } from "react-i18next";
import { useOBDStore } from "@/core/obd/obdService";
import { isStale, isEngineRunning, boostBar, type VehicleSnapshot } from "@/core/obd/vehicleSnapshot";
import { useAppSettings, type AppSettingsState } from "@/core/settings/appSettings";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import { useTripRecorder } from "@/core/trip/tripRecorder";
import { useLiveClock } from "@/hooks/useLiveClock";
import * as DM from "@/core/dashboard/dashMetrics";
import * as FC from "@/core/fuel/fuelCalculator";
import * as CM from "@/core/dashboard/clusterMath";
import { Formatters, unavailable } from "@/design/formatters";
import { semanticFor, coolantZones, fuelZones, voltageZones } from "@/design/gaugeZone";
import type { SemanticColor } from "@/design/tokens";

export interface Reading {
  value?: number;
  text: string;
  frac: number;
  semantic: SemanticColor;
}

export interface ClusterModel {
  hasData: boolean;
  speed: Reading & { unit: string; labels: string[]; nightFrac: number };
  rpm: { value?: number; frac: number; redFrac: number; labels: string[]; kText: string; fullText: string };
  coolant: Reading & { unit: string };
  fuel: Reading & { unit: string };
  oil: Reading & { unit: string };
  boost: Reading & { unit: string };
  voltage: Reading & { unit: string };
  load: { frac?: number };
  cons: { instL100?: number; instText: string; instUnit: string; avgL100?: number; avgText: string };
  trip: { active: boolean; distanceText: string; avgText: string };
  warnings: CM.NightWarning[];
  nightMonitored: number;
}

type T = (key: string, opts?: Record<string, unknown>) => string;

export interface BuildArgs {
  snapshot: VehicleSnapshot;
  connected: boolean;
  settings: AppSettingsState;
  redlineRpm?: number;
  trip: { active: boolean; distanceKm: number; avgL100?: number };
  t: T;
}

export function buildClusterModel({ snapshot, connected, settings, redlineRpm, trip, t }: BuildArgs): ClusterModel {
  const hasData = connected && !isStale(snapshot);
  const na = unavailable();
  const pick = (v: number | undefined) => (hasData ? v : undefined);

  const reading = (v: number | undefined, text: (v: number) => string, frac: (v: number) => number, sem: SemanticColor | ((v: number) => SemanticColor)): Reading => {
    if (v == null) return { text: na, frac: 0, semantic: "inactive" };
    return { value: v, text: text(v), frac: frac(v), semantic: typeof sem === "function" ? sem(v) : sem };
  };

  const kmh = pick(snapshot.speedKmh);
  const dial = CM.dialOverrides(settings);
  const sScale = CM.speedScale(settings.unitSystem, dial.speedMaxKmh);
  const sv = DM.displaySpeed(kmh, settings);
  const speed = {
    ...reading(sv, (v) => String(Math.round(v)), (v) => CM.clamp01(v / sScale.max), "nominal"),
    unit: t(DM.speedUnitKey(settings)),
    labels: sScale.labels,
    nightFrac: kmh != null ? CM.nightSpeedFrac(kmh, dial.speedMaxKmh) : 0,
  };

  const rScale = CM.rpmScale(redlineRpm, dial);
  const rpmV = pick(snapshot.rpm);
  const rpm = {
    value: rpmV,
    frac: rpmV != null ? CM.clamp01(rpmV / rScale.max) : 0,
    redFrac: rScale.redFrac,
    labels: rScale.labels,
    kText: rpmV != null ? Formatters.number(rpmV / 1000, 1) : na,
    fullText: rpmV != null ? String(Math.round(rpmV / 10) * 10) : na,
  };

  const coolantC = pick(snapshot.coolantC);
  const coolant = {
    ...reading(
      DM.displayTemp(coolantC, settings),
      (v) => String(Math.round(v)),
      () => CM.coolantFrac(coolantC as number),
      () => semanticFor(coolantC as number, coolantZones(true))
    ),
    unit: t(DM.tempUnitKey(settings)),
  };
  const fuelPct = pick(snapshot.fuelLevelPct);
  const fuel = {
    ...reading(fuelPct, (v) => String(Math.round(v)), (v) => CM.clamp01(v / 100), (v) => semanticFor(v, fuelZones())),
    unit: t("unit.percent"),
  };
  const oilC = pick(snapshot.oilTempC);
  const oil = {
    ...reading(DM.displayTemp(oilC, settings), (v) => String(Math.round(v)), () => CM.oilFrac(oilC as number), () => CM.oilSemantic(oilC as number)),
    unit: t(DM.tempUnitKey(settings)),
  };
  const bBar = hasData ? boostBar(snapshot) : undefined;
  const boost = {
    ...reading(
      hasData ? DM.boostValue(snapshot, settings) : undefined,
      () => Formatters.boost(bBar, settings).replace(/\s*\S+$/, ""),
      () => CM.boostFrac(bBar as number),
      "nominal"
    ),
    unit: t(DM.boostUnitKey(settings)),
  };
  const volts = pick(snapshot.voltage);
  const voltage = {
    ...reading(volts, (v) => Formatters.number(v, 1), CM.voltageFrac, (v) => semanticFor(v, voltageZones())),
    unit: t("unit.volt"),
  };

  const engineLoad = pick(snapshot.engineLoadPct);
  const rate = hasData
    ? FC.fuelRateLh(snapshot, settings.fuelType, settings.displacementL, settings.volumetricEfficiency, settings.fuelCalibrationFactor)
    : undefined;
  const { l100, idleLh } = FC.instantL100(rate, hasData ? snapshot.speedKmh : undefined);
  const inst = DM.instantValueText(snapshot, l100, idleLh, settings);
  const instKnown = hasData && inst.value != null;
  const avgL100 = trip.active && trip.avgL100 != null && trip.avgL100 > 0 ? trip.avgL100 : undefined;

  return {
    hasData,
    speed,
    rpm,
    coolant,
    fuel,
    oil,
    boost,
    voltage,
    load: { frac: engineLoad != null ? CM.loadFrac(engineLoad) : undefined },
    cons: {
      instL100: l100,
      instText: instKnown ? Formatters.number(inst.value, 1) : na,
      instUnit: t(DM.instantUnitKey(snapshot, idleLh, settings)),
      avgL100,
      avgText: avgL100 != null ? Formatters.consumption(avgL100, settings) : na,
    },
    trip: {
      active: trip.active,
      distanceText: trip.active ? Formatters.distance(trip.distanceKm, settings) : na,
      avgText: avgL100 != null ? Formatters.consumption(avgL100, settings) : na,
    },
    warnings: CM.nightWarnings({
      hasData, coolantC, oilTempC: oilC, voltage: volts, fuelPct, engineRunning: isEngineRunning(snapshot),
    }),
    nightMonitored: CM.nightMonitoredCount({
      hasData, coolantC, oilTempC: oilC, voltage: volts, fuelPct, engineRunning: true,
    }),
  };
}

export function demoClusterModel(settings: AppSettingsState, t: T): ClusterModel {
  return buildClusterModel({
    snapshot: {
      timestamp: Date.now(),
      speedKmh: 87,
      rpm: 2600,
      coolantC: 90,
      fuelLevelPct: 62,
      oilTempC: 96,
      boostActualKpa: 165,
      baroKpa: 101,
      voltage: 14.1,
      engineLoadPct: 35,
      engineFuelRateLh: 5.5,
    },
    connected: true,
    settings,
    redlineRpm: 7000,
    trip: { active: true, distanceKm: 12.4, avgL100: 6.8 },
    t,
  });
}

export function useClusterModel(): ClusterModel {
  const { t } = useTranslation();
  const [snapshot, setSnapshot] = useState(() => useOBDStore.getState().snapshot);
  const [focused, setFocused] = useState(true);
  useFocusEffect(
    useCallback(() => {
      setFocused(true);
      setSnapshot(useOBDStore.getState().snapshot);
      const unsub = useOBDStore.subscribe((s) => setSnapshot(s.snapshot));
      return () => {
        unsub();
        setFocused(false);
      };
    }, [])
  );
  const now = useLiveClock(focused ? 1000 : null); // re-evaluates isStale when updates stop
  const connected = useOBDStore((s) => s.connection.status === "connected");
  const settings = useAppSettings();
  const redlineRpm = useVehicleProfile().redlineRpm;
  const kind = useTripRecorder((s) => s.state.kind);
  const distanceKm = useTripRecorder((s) => s.live.distanceKm);
  const avgL100 = useTripRecorder((s) => s.live.avgL100);
  const active = kind === "recording" || kind === "paused";

  // eslint-disable-next-line react-hooks/exhaustive-deps
  return useMemo(
    () => buildClusterModel({ snapshot, connected, settings, redlineRpm, trip: { active, distanceKm, avgL100 }, t }),
    [snapshot, connected, settings, redlineRpm, active, distanceKm, avgL100, t, now]
  );
}
