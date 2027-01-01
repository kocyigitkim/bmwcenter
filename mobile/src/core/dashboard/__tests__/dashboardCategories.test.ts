import {
  DASH_CATEGORIES, categoryLayout, buildMetric, hasLiveData, rpmCaptionKey, METRIC_SPEC, type MetricId,
} from "../dashboardCategories";
import { rpmScale } from "../clusterMath";
import { useAppSettings } from "../../settings/appSettings";

const base = useAppSettings.getState();
const t = (k: string) => k;
const snap = (o: object) => ({ timestamp: Date.now(), ...o });
const m = (id: MetricId, s: object, settings = base, hasData = true) =>
  buildMetric(id, { snapshot: snap(s), hasData, settings, t });

describe("dashboard categories", () => {
  it("layouts", () => {
    for (const c of DASH_CATEGORIES) expect(categoryLayout(c, { isTurbo: true })).toBeDefined();
    const o = categoryLayout("overview", { isTurbo: true });
    expect(o.gauges).toEqual(["speed", "rpm"]);
    expect(o.cards).toEqual(["coolant", "fuelLevel", "voltage", "intakeAir"]);
  });
  it("turbo switches cards", () => {
    expect(categoryLayout("performance", { isTurbo: true }).cards[0]).toBe("boost");
    expect(categoryLayout("performance", { isTurbo: false }).cards[0]).toBe("timingAdvance");
    expect(categoryLayout("cooling", { isTurbo: true }).cards[1]).toBe("intercooler");
    expect(categoryLayout("cooling", { isTurbo: false }).cards[1]).toBe("ambient");
  });
  it("no data gives placeholders", () => {
    for (const id of Object.keys(METRIC_SPEC) as MetricId[]) {
      const v = m(id, { speedKmh: 50, rpm: 2000, coolantC: 90 }, base, false);
      expect(v).toMatchObject({ text: "--", frac: 0, semantic: "inactive", badge: false });
    }
  });
  it("coolant", () => {
    expect(m("coolant", { coolantC: 90 })).toMatchObject({ text: "90", badge: true });
    expect(m("coolant", { coolantC: 112 })).toMatchObject({ semantic: "critical", badge: false });
    expect(m("coolant", { coolantC: 60 })).toMatchObject({ semantic: "cold", badge: false });
  });
  it("fuel", () => {
    expect(m("fuelLevel", { fuelLevelPct: 72 })).toMatchObject({ frac: 0.72, badge: true });
    expect(m("fuelLevel", { fuelLevelPct: 5 }).semantic).toBe("critical");
  });
  it("voltage", () => {
    const v = m("voltage", { voltage: 14.4 });
    expect(v.text).toMatch(/14[.,]4/);
    expect(v.badge).toBe(true);
    expect(m("voltage", { voltage: 11 }).semantic).toBe("critical");
  });
  it("intake air is not zoned", () => {
    expect(m("intakeAir", { intakeAirC: 36 })).toMatchObject({ text: "36", badge: false });
  });
  it("fahrenheit", () => {
    const v = m("coolant", { coolantC: 90 }, { ...base, temperatureUnit: "fahrenheit" });
    expect(v).toMatchObject({ text: "194", unit: "unit.fahrenheit", badge: true });
  });
  it("rpm caption and redline", () => {
    expect(rpmCaptionKey(750, 0, 750)).toBe("dashboard.gauge.idle");
    expect(rpmCaptionKey(3000, 50)).toBeUndefined();
    expect(rpmCaptionKey(0, 0)).toBe("dashboard.gauge.engineOff");
    expect(m("rpm", { rpm: rpmScale(7000).redFrom }).semantic).toBe("critical");
  });
  it("hasLiveData", () => {
    expect(hasLiveData(false, snap({}))).toBe(false);
    expect(hasLiveData(true, { timestamp: Date.now() - 10000 })).toBe(false);
    expect(hasLiveData(true, snap({}))).toBe(true);
  });
});

describe("zone bands", () => {
  it("rpm has a critical band from the redline to the end", () => {
    const z = m("rpm", { rpm: 3000 }).zones!;
    expect(z).toHaveLength(1);
    expect(z[0]).toMatchObject({ semantic: "critical", to: 1 });
    expect(z[0].from).toBeCloseTo(rpmScale(undefined).redFrac, 5);
  });
  it("coolant has cold, attention and critical bands in order, all within 0..1", () => {
    const z = m("coolant", { coolantC: 90 }).zones!;
    expect(z.map((b) => b.semantic)).toEqual(["cold", "attention", "critical"]);
    for (const b of z) {
      expect(b.from).toBeGreaterThanOrEqual(0);
      expect(b.to).toBeLessThanOrEqual(1);
      expect(b.to).toBeGreaterThan(b.from);
    }
  });
  it("fuel and voltage have zones, intake air does not, and no-data keeps zones", () => {
    expect(m("fuelLevel", { fuelLevelPct: 50 }).zones!.map((b) => b.semantic)).toEqual(["critical", "attention"]);
    expect(m("voltage", { voltage: 14 }).zones!.length).toBeGreaterThan(0);
    expect(m("intakeAir", { intakeAirC: 30 }).zones).toBeUndefined();
    expect(m("coolant", {}, base, false).zones).toBeDefined();
  });
  it("gauge scales", () => {
    expect(m("rpm", { rpm: 1000 }).scale![0]).toBe("0");
    expect(m("speed", { speedKmh: 10 }).scale).toBeDefined();
  });
});
