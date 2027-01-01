import * as M from "../clusterMath";
import { speedZones, speedZonesForMax } from "../../../design/gaugeZone";

describe("rpmScale", () => {
  it("scales 7000", () => {
    const s = M.rpmScale(7000);
    expect(s.max).toBe(7000);
    expect(s.redFrom).toBe(6000);
    expect(s.labels).toEqual(["0", "1", "2", "3", "4", "5", "6", "7"]);
  });
  it("scales 4500", () => {
    const s = M.rpmScale(4500);
    expect(s.max).toBe(5000);
    expect(s.redFrom).toBe(4000);
  });
  it("falls back", () => {
    for (const v of [undefined, 0, -5]) expect(M.rpmScale(v).max).toBe(7000);
  });
});

describe("speedScale", () => {
  it("metric and imperial", () => {
    const a = M.speedScale("metric");
    expect([a.max, a.labels[0], a.labels[a.labels.length - 1]]).toEqual([240, "0", "240"]);
    const b = M.speedScale("imperial");
    expect([b.max, b.labels[0], b.labels[b.labels.length - 1]]).toEqual([150, "0", "150"]);
  });
});

describe("shiftLightsLit", () => {
  it("bounds and monotonic", () => {
    expect(M.shiftLightsLit(0.42)).toBe(0);
    expect(M.shiftLightsLit(0)).toBe(0);
    expect(M.shiftLightsLit(0.92)).toBe(12);
    expect(M.shiftLightsLit(1.5)).toBe(12);
    let prev = 0;
    for (let f = 0; f <= 1.0001; f += 0.01) {
      const v = M.shiftLightsLit(f);
      expect(v).toBeGreaterThanOrEqual(prev);
      expect(v).toBeGreaterThanOrEqual(0);
      expect(v).toBeLessThanOrEqual(12);
      prev = v;
    }
  });
});

describe("segmentIsRed", () => {
  it.each([[28, 24], [30, 26], [24, 21]])("n=%i first red %i", (n, first) => {
    expect(M.segmentIsRed(first - 1, n, 6 / 7)).toBe(false);
    expect(M.segmentIsRed(first, n, 6 / 7)).toBe(true);
  });
});

describe("seg7", () => {
  it("text", () => {
    expect(M.seg7Text(undefined)).toBe(" --");
    expect(M.seg7Text(7)).toBe("  7");
    expect(M.seg7Text(123)).toBe("123");
    expect(M.seg7Text(87.6)).toBe(" 88");
  });
  it("map", () => {
    expect(M.seg7Segments("8")).toHaveLength(7);
    for (const v of [undefined, 7, 123, 87.6, 1234]) for (const ch of M.seg7Text(v)) expect(M.seg7Segments(ch)).toBeDefined();
    for (const ch of "0123456789- ") expect(typeof M.seg7Segments(ch)).toBe("string");
  });
});

describe("loadZone", () => {
  it("boundaries", () => {
    expect(M.loadZone(0)).toBe("eco");
    expect(M.loadZone(M.ECO_MAX - 0.001)).toBe("eco");
    expect(M.loadZone(M.ECO_MAX)).toBe("neutral");
    expect(M.loadZone(M.POWER_MIN - 0.001)).toBe("neutral");
    expect(M.loadZone(M.POWER_MIN)).toBe("power");
    expect(M.loadZone(1)).toBe("power");
  });
});

describe("nightWarnings", () => {
  const ok = { hasData: true, engineRunning: true };
  it("empty cases", () => {
    expect(M.nightWarnings({ hasData: false, engineRunning: true, coolantC: 120, fuelPct: 1 })).toEqual([]);
    expect(M.nightWarnings(ok)).toEqual([]);
    expect(M.nightWarnings({ ...ok, coolantC: 40 })).toEqual([]);
  });
  it("coolant", () => {
    expect(M.nightWarnings({ ...ok, coolantC: 120 })[0]).toEqual({ kind: "coolant", semantic: "critical" });
    expect(M.nightWarnings({ ...ok, coolantC: 107 })[0].semantic).toBe("attention");
  });
  it("oil", () => {
    expect(M.nightWarnings({ ...ok, oilTempC: 125 })).toEqual([]);
    expect(M.nightWarnings({ ...ok, oilTempC: 126 })).toEqual([{ kind: "oil", semantic: "critical" }]);
  });
  it("voltage depends on engine", () => {
    expect(M.nightWarnings({ ...ok, engineRunning: false, voltage: 10 })).toEqual([]);
    expect(M.nightWarnings({ ...ok, voltage: 10 })[0].kind).toBe("voltage");
  });
  it("fuel", () => {
    expect(M.nightWarnings({ ...ok, fuelPct: 5 })[0]).toEqual({ kind: "fuel", semantic: "critical" });
  });
  it("ordering", () => {
    const w = M.nightWarnings({ ...ok, coolantC: 107, oilTempC: 130, voltage: 10, fuelPct: 12 });
    expect(w.map((x) => x.kind)).toEqual(["oil", "voltage", "coolant", "fuel"]);
    const w2 = M.nightWarnings({ ...ok, coolantC: 120, oilTempC: 130, voltage: 10, fuelPct: 3 });
    expect(w2.map((x) => x.kind)).toEqual(["coolant", "oil", "voltage", "fuel"]);
  });
  it("monitored count", () => {
    expect(M.nightMonitoredCount({ ...ok })).toBe(0);
    expect(M.nightMonitoredCount({ ...ok, coolantC: 1, fuelPct: 2 })).toBe(2);
  });
});

describe("dial overrides", () => {
  it("unset values keep the profile defaults", () => {
    expect(M.dialOverrides({ dialSpeedMaxKmh: 0, dialRpmMax: 0, dialRedlineRpm: 0 })).toEqual({});
    expect(M.rpmScale(7000, {}).redFrom).toBe(6000);
    expect(M.speedScale("metric", undefined).max).toBe(240);
  });
  it("custom speed maximum gives labels in the display unit", () => {
    const a = M.speedScale("metric", 180);
    expect([a.max, a.labels[a.labels.length - 1]]).toEqual([180, "180"]);
    const b = M.speedScale("imperial", 160);
    expect(b.max).toBe(100);
    expect(b.labels).toEqual(["0", "20", "40", "60", "80", "100"]);
    expect(M.speedMaxDisplay(320, "imperial")).toBe(200);
  });
  it("custom rpm maximum and clamped redline", () => {
    const a = M.rpmScale(7000, { rpmMax: 9000 });
    expect(a.max).toBe(9000);
    expect(a.labels.length).toBe(10);
    expect(a.redFrom).toBe(6000);
    const b = M.rpmScale(7000, { rpmMax: 6000, redlineRpm: 8000 });
    expect(b.redFrom).toBe(5500);
    expect(b.redFrac).toBeCloseTo(5500 / 6000);
    const c = M.rpmScale(7000, { rpmMax: 5500 });
    expect(c.labels).toEqual(["0", "", "1", "", "2", "", "3", "", "4", "", "5", ""]);
    expect(M.redlineOptions(5000).at(-1)).toBe(4500);
  });
  it("speed zone bands scale with the maximum", () => {
    const z = speedZonesForMax(200);
    expect(z.map((x) => [x.from, x.to])).toEqual([[0, 130], [130, 160], [160, 200]]);
    expect(speedZonesForMax(undefined)).toEqual(speedZones());
  });
});
