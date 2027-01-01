import type { VehicleSnapshot } from "@/core/obd/vehicleSnapshot";
import { isStale, boostBar } from "@/core/obd/vehicleSnapshot";
import type { AppSettingsState } from "@/core/settings/appSettings";
import * as DM from "@/core/dashboard/dashMetrics";
import * as FC from "@/core/fuel/fuelCalculator";
import * as CM from "@/core/dashboard/clusterMath";
import { unavailable } from "@/design/formatters";
import { formatNumber } from "@/design/metricFormatter";
import { semanticFor, coolantZones, fuelZones, voltageZones, speedZones, speedZonesForMax, type GaugeZone } from "@/design/gaugeZone";
import type { SemanticColor } from "@/design/tokens";

export type DashCategory = "overview" | "performance" | "fuel" | "diagnostics" | "cooling";
export const DASH_CATEGORIES: DashCategory[] = ["overview", "performance", "fuel", "diagnostics", "cooling"];
export const CATEGORY_ICON: Record<DashCategory, string> = {
  overview: "view-grid-outline",
  performance: "speedometer",
  fuel: "gas-station-outline",
  diagnostics: "engine-outline",
  cooling: "thermometer",
};
export const categoryLabelKey = (c: DashCategory) => `dashboard.category.${c}`;

export type MetricId =
  | "speed" | "rpm" | "coolant" | "fuelLevel" | "voltage" | "intakeAir" | "boost" | "timingAdvance"
  | "engineLoad" | "throttle" | "oilTemp" | "instant" | "range" | "fuelRate" | "stft" | "ltft"
  | "radiatorOutlet" | "intercooler" | "transOil" | "ambient" | "milDistance" | "clearDistance";

export interface CategoryLayout {
  panel: "metrics" | "diagnostics";
  gauges?: [MetricId, MetricId];
  cards: MetricId[];
  dailyFuel: boolean;
}

export function categoryLayout(c: DashCategory, o: { isTurbo: boolean }): CategoryLayout {
  switch (c) {
    case "overview":
      return { panel: "metrics", gauges: ["speed", "rpm"], cards: ["coolant", "fuelLevel", "voltage", "intakeAir"], dailyFuel: true };
    case "performance":
      return { panel: "metrics", gauges: ["speed", "rpm"], cards: [o.isTurbo ? "boost" : "timingAdvance", "engineLoad", "throttle", "oilTemp"], dailyFuel: false };
    case "fuel":
      return { panel: "metrics", gauges: ["fuelLevel", "instant"], cards: ["range", "fuelRate", "stft", "ltft"], dailyFuel: true };
    case "cooling":
      return { panel: "metrics", gauges: ["coolant", "oilTemp"], cards: ["radiatorOutlet", o.isTurbo ? "intercooler" : "ambient", "transOil", "intakeAir"], dailyFuel: false };
    case "diagnostics":
      return { panel: "diagnostics", cards: ["milDistance", "clearDistance"], dailyFuel: false };
  }
}

export const METRIC_SPEC: Record<MetricId, { labelKey: string; icon: string; progress: boolean; zoned: boolean }> = {
  speed: { labelKey: "metric.speed", icon: "speedometer", progress: false, zoned: false },
  rpm: { labelKey: "metric.rpm", icon: "engine-outline", progress: false, zoned: false },
  coolant: { labelKey: "metric.coolant", icon: "thermometer", progress: true, zoned: true },
  fuelLevel: { labelKey: "metric.fuelLevel", icon: "gas-station-outline", progress: true, zoned: true },
  voltage: { labelKey: "metric.voltage", icon: "car-battery", progress: false, zoned: true },
  intakeAir: { labelKey: "dashboard.metric.intakeAirTemp", icon: "weather-windy", progress: false, zoned: false },
  boost: { labelKey: "metric.boost", icon: "turbine", progress: false, zoned: false },
  timingAdvance: { labelKey: "metric.ignitionAdvance", icon: "flash-outline", progress: false, zoned: false },
  engineLoad: { labelKey: "metric.engineLoad", icon: "gauge", progress: true, zoned: false },
  throttle: { labelKey: "metric.throttle", icon: "car-cruise-control", progress: true, zoned: false },
  oilTemp: { labelKey: "metric.oilTemp", icon: "oil-temperature", progress: false, zoned: true },
  instant: { labelKey: "metric.instant", icon: "water-outline", progress: false, zoned: false },
  range: { labelKey: "metric.range", icon: "map-marker-distance", progress: false, zoned: false },
  fuelRate: { labelKey: "dashboard.metric.fuelRate", icon: "gas-station-outline", progress: false, zoned: false },
  stft: { labelKey: "metric.fuelTrimShort", icon: "chart-line-variant", progress: false, zoned: false },
  ltft: { labelKey: "metric.fuelTrimLong", icon: "chart-line", progress: false, zoned: false },
  radiatorOutlet: { labelKey: "metric.radiatorOutlet", icon: "radiator", progress: false, zoned: false },
  intercooler: { labelKey: "metric.intercooler", icon: "snowflake", progress: false, zoned: false },
  transOil: { labelKey: "metric.transmissionOilTemp", icon: "cog-outline", progress: false, zoned: false },
  ambient: { labelKey: "metric.ambient", icon: "weather-partly-cloudy", progress: false, zoned: false },
  milDistance: { labelKey: "dashboard.metric.milDistance", icon: "engine-outline", progress: false, zoned: false },
  clearDistance: { labelKey: "dashboard.metric.clearDistance", icon: "eraser", progress: false, zoned: false },
};

export interface MetricView {
  id: MetricId;
  /** Snapshot fields this value is read or derived from; stale when any of them is. */
  fields: string[];
  labelKey: string;
  icon: string;
  text: string;
  unit: string;
  frac: number;
  semantic: SemanticColor;
  badge: boolean;
  progress: boolean;
  caption?: string;
  hasValue: boolean;
  /** Non-nominal zones as fractions of the gauge / bar range. */
  zones?: ZoneBand[];
  /** Labels at the major ticks (gauges only). */
  scale?: string[];
}

const FUEL_IN = ["speedKmh", "engineFuelRateLh", "mafGs", "mapKpa", "intakeAirC", "rpm"];
const METRIC_FIELDS: Record<MetricId, string[]> = {
  speed: ["speedKmh"], rpm: ["rpm"], coolant: ["coolantC"], fuelLevel: ["fuelLevelPct"], voltage: ["voltage"],
  intakeAir: ["intakeAirC"], boost: ["mapKpa", "baroKpa"], timingAdvance: ["timingAdvance"], engineLoad: ["engineLoadPct"],
  throttle: ["throttlePct"], oilTemp: ["oilTempC"], instant: FUEL_IN, range: [...FUEL_IN, "fuelLevelPct"], fuelRate: FUEL_IN,
  stft: ["stftBank1"], ltft: ["ltftBank1"], radiatorOutlet: ["radiatorOutletC"], intercooler: ["intercoolerC"],
  transOil: ["transmissionOilTempC"], ambient: ["ambientC"], milDistance: ["distanceWithMILKm"], clearDistance: ["distanceSinceClearKm"],
};

export interface ZoneBand {
  from: number;
  to: number;
  semantic: SemanticColor;
}

/** Converts value-space zones into fractions with `fracOf`, keeping only non-nominal, non-empty bands. */
export function zoneBands(zones: GaugeZone[], fracOf: (v: number) => number): ZoneBand[] {
  return zones
    .filter((z) => z.semantic !== "nominal")
    .map((z) => ({ from: fracOf(z.from), to: fracOf(z.to), semantic: z.semantic }))
    .filter((z) => z.to - z.from > 0.001);
}

const linearLabels = (min: number, max: number, count: number, fmt: (v: number) => string) =>
  Array.from({ length: count }, (_, i) => fmt(min + ((max - min) * i) / (count - 1)));

export interface MetricCtx {
  snapshot: VehicleSnapshot;
  hasData: boolean;
  settings: AppSettingsState;
  redlineRpm?: number;
  idleRpm?: number;
  t: (k: string, o?: any) => string; // eslint-disable-line @typescript-eslint/no-explicit-any
}

export const hasLiveData = (connected: boolean, s: VehicleSnapshot) => connected && !isStale(s);

export function rpmCaptionKey(rpm?: number, speedKmh?: number, idleRpm = 800): string | undefined {
  if (rpm == null) return undefined;
  if (rpm <= 300) return "dashboard.gauge.engineOff";
  if (rpm < idleRpm + 300 && (speedKmh ?? 0) <= 3) return "dashboard.gauge.idle";
  return undefined;
}

interface Raw {
  v?: number;
  text?: (v: number) => string;
  unit: string;
  frac?: (v: number) => number;
  sem?: (v: number) => SemanticColor;
  caption?: string;
  zones?: ZoneBand[];
  scale?: string[];
}

const round0 = (v: number) => String(Math.round(v));
const signed1 = (v: number) => `${v > 0 ? "+" : ""}${formatNumber(v, 1)}`;

export function buildMetric(id: MetricId, ctx: MetricCtx): MetricView {
  const { snapshot: s, hasData, settings, t } = ctx;
  const spec = METRIC_SPEC[id];
  const pick = (v: number | undefined) => (hasData ? v : undefined);
  const temp = (c: number | undefined) => DM.displayTemp(pick(c), settings);
  const tUnit = t(DM.tempUnitKey(settings));
  const miles = settings.unitSystem === "imperial";
  const dist = (km: number | undefined) => (km == null ? undefined : miles ? km * 0.621371 : km);
  const distUnit = t(miles ? "unit.mi" : "unit.km");
  const tempFrac = (v: number) => DM.progress(v, DM.tempRange(settings));

  const r = ((): Raw => {
    switch (id) {
      case "speed": {
        const kmh = pick(s.speedKmh);
        const maxKmh = CM.dialOverrides(settings).speedMaxKmh;
        const sScale = CM.speedScale(settings.unitSystem, maxKmh);
        const zones = speedZonesForMax(maxKmh);
        return {
          v: DM.displaySpeed(kmh, settings), text: round0, unit: t(DM.speedUnitKey(settings)),
          frac: (v) => CM.clamp01(v / sScale.max),
          sem: () => semanticFor(kmh as number, zones),
          zones: zoneBands(zones, (z) => CM.clamp01((DM.displaySpeed(z, settings) as number) / sScale.max)),
          scale: sScale.labels,
        };
      }
      case "rpm": {
        const sc = CM.rpmScale(ctx.redlineRpm, CM.dialOverrides(settings));
        const cap = rpmCaptionKey(pick(s.rpm), s.speedKmh, ctx.idleRpm);
        return {
          v: pick(s.rpm), text: (v) => String(Math.round(v / 10) * 10), unit: t("unit.rpm"),
          frac: (v) => CM.clamp01(v / sc.max), sem: (v) => (v >= sc.redFrom ? "critical" : "nominal"),
          caption: cap ? t(cap) : undefined,
          zones: [{ from: sc.redFrom / sc.max, to: 1, semantic: "critical" }],
          scale: sc.labels,
        };
      }
      case "coolant":
        return { v: temp(s.coolantC), text: round0, unit: tUnit, frac: () => CM.coolantFrac(s.coolantC as number), sem: () => semanticFor(s.coolantC as number, coolantZones(true)), zones: zoneBands(coolantZones(true), CM.coolantFrac), scale: linearLabels(50, 130, 5, (c) => round0(DM.displayTemp(c, settings) as number)) };
      case "fuelLevel":
        return { v: pick(s.fuelLevelPct), text: round0, unit: t("unit.percent"), frac: (v) => CM.clamp01(v / 100), sem: (v) => semanticFor(v, fuelZones()), zones: zoneBands(fuelZones(), (v) => CM.clamp01(v / 100)), scale: linearLabels(0, 100, 5, round0) };
      case "voltage":
        return { v: pick(s.voltage), text: (v) => formatNumber(v, 1), unit: t("unit.volt"), frac: CM.voltageFrac, sem: (v) => semanticFor(v, voltageZones()), zones: zoneBands(voltageZones(), CM.voltageFrac), scale: linearLabels(11, 15.5, 4, (v) => formatNumber(v, 1)) };
      case "intakeAir":
        return { v: temp(s.intakeAirC), text: round0, unit: tUnit, frac: tempFrac };
      case "boost": {
        const digits = settings.pressureUnit === "bar" ? 2 : settings.pressureUnit === "psi" ? 1 : 0;
        return {
          v: hasData ? DM.boostValue(s, settings) : undefined, text: (v) => formatNumber(v, digits), unit: t(DM.boostUnitKey(settings)),
          frac: () => CM.boostFrac(boostBar(s) as number),
        };
      }
      case "timingAdvance":
        return { v: pick(s.timingAdvance), text: (v) => formatNumber(v, 1), unit: t("unit.degree"), frac: (v) => CM.clamp01((v + 10) / 60) };
      case "engineLoad":
        return { v: pick(s.engineLoadPct), text: round0, unit: t("unit.percent"), frac: (v) => CM.clamp01(v / 100) };
      case "throttle":
        return { v: pick(s.throttlePct), text: round0, unit: t("unit.percent"), frac: (v) => CM.clamp01(v / 100) };
      case "oilTemp":
        return { v: temp(s.oilTempC), text: round0, unit: tUnit, frac: () => CM.oilFrac(s.oilTempC as number), sem: () => CM.oilSemantic(s.oilTempC as number), zones: [{ from: CM.oilFrac(CM.OIL_TEMP_HIGH_C), to: 1, semantic: "critical" }], scale: linearLabels(40, 140, 5, (c) => round0(DM.displayTemp(c, settings) as number)) };
      case "instant": {
        const rate = hasData ? FC.fuelRateLh(s, settings.fuelType, settings.displacementL, settings.volumetricEfficiency, settings.fuelCalibrationFactor) : undefined;
        const { l100, idleLh } = FC.instantL100(rate, hasData ? s.speedKmh : undefined);
        const inst = DM.instantValueText(s, l100, idleLh, settings);
        return {
          v: hasData ? inst.value : undefined, text: (v) => formatNumber(v, 1), unit: t(DM.instantUnitKey(s, idleLh, settings)),
          frac: (v) => (inst.isIdle ? CM.clamp01(v / 4) : CM.consumptionFrac(l100 as number)),
        };
      }
      case "range": {
        const rate = hasData ? FC.fuelRateLh(s, settings.fuelType, settings.displacementL, settings.volumetricEfficiency, settings.fuelCalibrationFactor) : undefined;
        const { l100 } = FC.instantL100(rate, hasData ? s.speedKmh : undefined);
        return { v: hasData ? dist(DM.rangeKm(s, l100, settings.tankCapacityL)) : undefined, text: round0, unit: distUnit };
      }
      case "fuelRate": {
        const rate = hasData ? FC.fuelRateLh(s, settings.fuelType, settings.displacementL, settings.volumetricEfficiency, settings.fuelCalibrationFactor) : undefined;
        return { v: rate, text: (v) => formatNumber(v, 1), unit: t("unit.literPerHour") };
      }
      case "stft":
        return { v: pick(s.stftBank1), text: signed1, unit: t("unit.percent") };
      case "ltft":
        return { v: pick(s.ltftBank1), text: signed1, unit: t("unit.percent") };
      case "radiatorOutlet":
        return { v: temp(s.radiatorOutletC), text: round0, unit: tUnit };
      case "intercooler":
        return { v: temp(s.intercoolerC), text: round0, unit: tUnit };
      case "transOil":
        return { v: temp(s.transmissionOilTempC), text: round0, unit: tUnit };
      case "ambient":
        return { v: temp(s.ambientC), text: round0, unit: tUnit };
      case "milDistance":
        return { v: hasData ? dist(s.distanceWithMILKm) : undefined, text: round0, unit: distUnit };
      case "clearDistance":
        return { v: hasData ? dist(s.distanceSinceClearKm) : undefined, text: round0, unit: distUnit };
    }
  })();

  const fields = id === "boost" && (s.mapKpa == null || s.baroKpa == null) ? ["boostActualKpa", "baroKpa"] : METRIC_FIELDS[id];
  const base = { id, fields, labelKey: spec.labelKey, icon: spec.icon, progress: spec.progress, unit: r.unit };
  if (r.v == null || !Number.isFinite(r.v)) {
    return { ...base, text: unavailable(), frac: 0, semantic: "inactive", badge: false, hasValue: false, zones: r.zones, scale: r.scale };
  }
  const semantic = r.sem ? r.sem(r.v) : "nominal";
  return {
    ...base,
    text: (r.text ?? round0)(r.v),
    frac: r.frac ? r.frac(r.v) : 0,
    semantic,
    badge: spec.zoned && semantic === "nominal",
    hasValue: true,
    caption: r.caption,
    zones: r.zones,
    scale: r.scale,
  };
}
