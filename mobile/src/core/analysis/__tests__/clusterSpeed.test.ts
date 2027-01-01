import { clusterPctFromReadings, clusterSpeedKmh } from "../clusterSpeed";

const base = { applySpeedCorrection: false, speedCalibrationFactor: 1, clusterSpeedPct: 0, clusterSpeedOffsetKmh: 0 };

describe("clusterSpeed", () => {
  test("no adjustment leaves the speed alone", () => {
    expect(clusterSpeedKmh(55, base)).toBe(55);
  });
  test("percentage plus a constant, only while moving", () => {
    const s = { ...base, clusterSpeedPct: 5, clusterSpeedOffsetKmh: 2 };
    expect(clusterSpeedKmh(100, s)).toBeCloseTo(107, 5);
    expect(clusterSpeedKmh(0, s)).toBe(0);
  });
  test("the GPS correction comes first when it is on", () => {
    const s = { ...base, applySpeedCorrection: true, speedCalibrationFactor: 0.95, clusterSpeedPct: 10 };
    expect(clusterSpeedKmh(100, s)).toBeCloseTo(104.5, 5);
  });
  test("works out the percentage from 'cluster shows 60, app shows 55'", () => {
    expect(clusterPctFromReadings(60, 55)).toBeCloseTo(9.1, 1);
    expect(clusterPctFromReadings(60, 55, 2)).toBeCloseTo(5.5, 1);
    expect(clusterPctFromReadings(0, 55)).toBeUndefined();
    expect(clusterPctFromReadings(200, 55)).toBe(15);
  });
});
