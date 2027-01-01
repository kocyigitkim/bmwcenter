import { buildClusterModel, demoClusterModel } from "../../../components/cluster/useClusterModel";
import { useAppSettings } from "../../settings/appSettings";

const settings = useAppSettings.getState();
const t = (k: string) => k;
const trip = { active: false, distanceKm: 0 };
const PH = "--";

function expectEmpty(m: ReturnType<typeof buildClusterModel>) {
  expect(m.hasData).toBe(false);
  for (const r of [m.speed, m.coolant, m.fuel, m.oil, m.boost, m.voltage]) {
    expect(r.value).toBeUndefined();
    expect(r.text).toBe(PH);
  }
  expect(m.rpm.value).toBeUndefined();
  expect(m.rpm.kText).toBe(PH);
  expect(m.load.frac).toBeUndefined();
}

describe("buildClusterModel", () => {
  const fresh = { timestamp: Date.now(), speedKmh: 50, rpm: 2000, coolantC: 90, fuelLevelPct: 50, voltage: 14 };
  it("not connected", () => expectEmpty(buildClusterModel({ snapshot: fresh, connected: false, settings, trip, t })));
  it("stale", () =>
    expectEmpty(buildClusterModel({ snapshot: { ...fresh, timestamp: Date.now() - 10000 }, connected: true, settings, trip, t })));
  it("missing sensors", () => {
    const m = buildClusterModel({ snapshot: fresh, connected: true, settings, trip, t });
    expect(m.hasData).toBe(true);
    expect(m.speed.value).toBeDefined();
    expect(m.rpm.value).toBe(2000);
    expect(m.oil.value).toBeUndefined();
    expect(m.oil.text).toBe(PH);
    expect(m.boost.value).toBeUndefined();
    expect(m.boost.text).toBe(PH);
  });
  it("demo", () => {
    const m = demoClusterModel(settings, t);
    expect(m.hasData).toBe(true);
    expect(m.speed.value).toBe(87);
  });
});
