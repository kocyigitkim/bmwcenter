import { semanticFor, coolantZones, fuelZones, voltageZones } from "../../design/gaugeZone";

export const clamp01 = (x: number) => Math.min(1, Math.max(0, x));

export interface DialOverrides {
  speedMaxKmh?: number;
  rpmMax?: number;
  redlineRpm?: number;
}

/** User dial limits from settings; 0 (unset) becomes undefined, meaning "profile default". */
export function dialOverrides(s: { dialSpeedMaxKmh?: number; dialRpmMax?: number; dialRedlineRpm?: number }): DialOverrides {
  const v = (n?: number) => (n != null && n > 0 ? n : undefined);
  return { speedMaxKmh: v(s.dialSpeedMaxKmh), rpmMax: v(s.dialRpmMax), redlineRpm: v(s.dialRedlineRpm) };
}

export const SPEED_MAX_OPTIONS_KMH = [160, 180, 200, 220, 240, 260, 280, 300, 320];
export const RPM_MAX_OPTIONS = [5000, 5500, 6000, 6500, 7000, 7500, 8000, 8500, 9000];

/** Redline choices for a dial maximum: 500 rpm steps, at least 500 below the maximum. */
export function redlineOptions(rpmMax: number): number[] {
  const out: number[] = [];
  for (let r = 3000; r <= rpmMax - 500; r += 500) out.push(r);
  return out;
}

/** Redline start, rounded to 500 and kept at least 500 below the dial maximum. */
export const clampRedline = (redFrom: number, max: number) =>
  Math.max(500, Math.min(Math.round(redFrom / 500) * 500, max - 500));

export function rpmScale(redlineRpm?: number, custom?: Pick<DialOverrides, "rpmMax" | "redlineRpm">) {
  const redline = redlineRpm != null && redlineRpm > 0 ? redlineRpm : 7000;
  const max = custom?.rpmMax ? Math.round(custom.rpmMax / 500) * 500 : Math.ceil(redline / 1000) * 1000;
  const profileRedFrom = Math.round(((redline * 6) / 7) / 500) * 500;
  const redFrom = custom?.redlineRpm
    ? clampRedline(custom.redlineRpm, max)
    : custom?.rpmMax
      ? clampRedline(profileRedFrom, max)
      : profileRedFrom;
  const half = max % 1000 !== 0;
  return {
    max,
    redFrom,
    redFrac: redFrom / max,
    // Whole thousands are labelled; on a 500-step maximum the half steps get blank labels so ticks stay even.
    labels: half
      ? Array.from({ length: max / 500 + 1 }, (_, i) => (i % 2 === 0 ? String(i / 2) : ""))
      : Array.from({ length: max / 1000 + 1 }, (_, i) => String(i)),
  };
}

const KMH_PER_MPH = 1.609344;

/** Dial maximum in the displayed unit: km/h as given, mph rounded to 10. */
export const speedMaxDisplay = (maxKmh: number, unitSystem: "metric" | "imperial") =>
  unitSystem === "metric" ? maxKmh : Math.round(maxKmh / KMH_PER_MPH / 10) * 10;

export function speedScale(unitSystem: "metric" | "imperial", maxKmh?: number) {
  let max: number;
  let step: number;
  if (maxKmh != null && maxKmh > 0) {
    max = speedMaxDisplay(maxKmh, unitSystem);
    step = [10, 20, 25, 40, 50].find((s) => max % s === 0 && max / s <= 8) ?? Math.ceil(max / 6 / 5) * 5;
    max = Math.ceil(max / step) * step;
  } else {
    [max, step] = unitSystem === "metric" ? [240, 40] : [150, 25];
  }
  return { max, labels: Array.from({ length: max / step + 1 }, (_, i) => String(i * step)) };
}

export const litSegments = (frac: number, n: number) => Math.round(clamp01(frac) * n);
export const litRevSegments = (frac: number, n: number) => Math.ceil(clamp01(frac) * n - 1e-9);
export const segmentIsRed = (i: number, n: number, redFrac: number) => i >= Math.round(redFrac * n);

export function shiftLightsLit(frac: number, count = 12) {
  return Math.min(count, Math.max(0, Math.ceil(((frac - 0.42) / 0.5) * count)));
}

const SEG7: Record<string, string> = {
  "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
  "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abfgcd", "-": "g", " ": "",
};
export const seg7Segments = (ch: string) => SEG7[ch] ?? "";

export function seg7Text(speed?: number): string {
  if (speed == null) return " --";
  return String(Math.round(speed)).slice(-3).padStart(3, " ");
}

export const coolantFrac = (c: number) => clamp01((c - 50) / 80);
export const oilFrac = (c: number) => clamp01((c - 40) / 100);
export const boostFrac = (bar: number) => clamp01(bar / 1.6);
export const voltageFrac = (v: number) => clamp01((v - 11) / 4.5);
export const loadFrac = (pct: number) => clamp01(pct / 100);
export const nightSpeedFrac = (kmh: number, maxKmh = 200) => clamp01(kmh / maxKmh);
export const consumptionFrac = (l100: number) => clamp01(l100 / 20);

/** Mirrors the "oil.high" alert rule. */
export const OIL_TEMP_HIGH_C = 125;
export const oilSemantic = (c: number): "critical" | "nominal" => (c > OIL_TEMP_HIGH_C ? "critical" : "nominal");

export const ECO_MAX = 110 / 270;
export const POWER_MIN = 200 / 270;
export function loadZone(frac: number): "eco" | "neutral" | "power" {
  return frac < ECO_MAX ? "eco" : frac >= POWER_MIN ? "power" : "neutral";
}

export interface NightInput {
  hasData: boolean;
  coolantC?: number;
  oilTempC?: number;
  voltage?: number;
  fuelPct?: number;
  engineRunning: boolean;
}
export type NightKind = "coolant" | "oil" | "voltage" | "fuel";
export interface NightWarning {
  kind: NightKind;
  semantic: "attention" | "critical";
}

const bad = (s: string): s is "attention" | "critical" => s === "attention" || s === "critical";

export function nightWarnings(i: NightInput): NightWarning[] {
  if (!i.hasData) return [];
  const out: NightWarning[] = [];
  if (i.coolantC != null) {
    const s = semanticFor(i.coolantC, coolantZones(true));
    if (bad(s)) out.push({ kind: "coolant", semantic: s });
  }
  if (i.oilTempC != null && i.oilTempC > OIL_TEMP_HIGH_C) out.push({ kind: "oil", semantic: "critical" });
  if (i.voltage != null && i.engineRunning) {
    const s = semanticFor(i.voltage, voltageZones());
    if (bad(s)) out.push({ kind: "voltage", semantic: s });
  }
  if (i.fuelPct != null) {
    const s = semanticFor(i.fuelPct, fuelZones());
    if (bad(s)) out.push({ kind: "fuel", semantic: s });
  }
  const order: NightKind[] = ["coolant", "oil", "voltage", "fuel"];
  return out.sort(
    (a, b) =>
      Number(b.semantic === "critical") - Number(a.semantic === "critical") ||
      order.indexOf(a.kind) - order.indexOf(b.kind)
  );
}

export function nightMonitoredCount(i: NightInput): number {
  return [i.coolantC, i.oilTempC, i.voltage, i.fuelPct].filter((v) => v != null).length;
}
