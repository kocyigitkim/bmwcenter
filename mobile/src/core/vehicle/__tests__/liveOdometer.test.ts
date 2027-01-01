jest.mock("../vehicleRepository", () => ({
  vehicleRepository: { addDistance: jest.fn(async () => undefined) },
  displayedOdometerKm: (v: { odometerKm: number; odometerOffsetKm: number }) => v.odometerKm + v.odometerOffsetKm,
}));
jest.mock("../useGarage", () => {
  const state = {
    vehicles: [{ id: "A", odometerKm: 100, odometerOffsetKm: 5 }],
    applyDistance: jest.fn(),
    updateVehicle: jest.fn(async () => undefined),
  };
  return { useGarage: { getState: () => state }, activeVehicleId: () => "A" };
});

import { distanceStepKm, shouldFlush, liveOdometer, useLiveOdometer, setOdometerReading } from "../liveOdometer";
import { vehicleRepository } from "../vehicleRepository";
import { useGarage } from "../useGarage";
import { setScope } from "../../session/scope";

const T = 1_700_000_000_000;
const connected = { status: "connected" } as const;
const drive = (n: number, real = true) => {
  for (let i = 0; i <= n; i += 1) liveOdometer.onSnapshot({ speedKmh: 360 / 3.6 } as never, connected, real, T + i * 1000);
};

beforeEach(() => {
  jest.clearAllMocks();
  setScope({ simulated: false, vehicleId: "A" });
  liveOdometer.reset();
});

it("integrates speed and rejects implausible steps", () => {
  expect(distanceStepKm({ t: 0, speedKmh: 60 }, { t: 1000, speedKmh: 60 })).toBeCloseTo(0.016667, 5);
  expect(distanceStepKm({ t: 0, speedKmh: 60 }, { t: 6000, speedKmh: 60 })).toBe(0);
  expect(distanceStepKm({ t: 1000, speedKmh: 60 }, { t: 1000, speedKmh: 60 })).toBe(0);
  expect(distanceStepKm({ t: 0, speedKmh: NaN }, { t: 1000, speedKmh: 60 })).toBe(0);
  expect(distanceStepKm({ t: 0, speedKmh: 400 }, { t: 1000, speedKmh: 400 })).toBe(0);
  expect(shouldFlush(0.1, 0, 1)).toBe(true);
  expect(shouldFlush(0.01, 0, 31_000)).toBe(true);
  expect(shouldFlush(0.01, 0, 1000)).toBe(false);
});

it("saves once 0.1 km has built up on a real adapter", async () => {
  drive(2); // 0.2 km at 100 m/s
  await liveOdometer.flush();
  expect(vehicleRepository.addDistance).toHaveBeenCalled();
  expect(useGarage.getState().applyDistance).toHaveBeenCalled();
});

it("counts but never saves in simulation or on a non-real adapter", async () => {
  setScope({ simulated: true });
  drive(2);
  await liveOdometer.flush();
  expect(useLiveOdometer.getState().pendingKm).toBeGreaterThan(0);
  setScope({ simulated: false });
  liveOdometer.reset();
  drive(2, false);
  expect(vehicleRepository.addDistance).not.toHaveBeenCalled();
});

it("a disconnect breaks the integration and a vehicle switch resets pending km", () => {
  setScope({ simulated: true });
  liveOdometer.onSnapshot({ speedKmh: 100 } as never, connected, true, T);
  liveOdometer.onSnapshot({ speedKmh: 100 } as never, { status: "disconnected" }, true, T + 1000);
  liveOdometer.onSnapshot({ speedKmh: 100 } as never, connected, true, T + 2000);
  expect(useLiveOdometer.getState().pendingKm).toBe(0);
  drive(1);
  setScope({ vehicleId: "B" });
  expect(useLiveOdometer.getState().pendingKm).toBe(0);
});

it("a manual reading sets offset = entered - counted distance", async () => {
  await setOdometerReading("A", 1000);
  expect(useGarage.getState().updateVehicle).toHaveBeenCalledWith("A", { odometerOffsetKm: 900 });
});
