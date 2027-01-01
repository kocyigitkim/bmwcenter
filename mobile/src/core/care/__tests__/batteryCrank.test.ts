import { emptyCareContext } from "../careTypes";
import type { VehicleSnapshot } from "../../obd/vehicleSnapshot";

const inserted: unknown[] = [];
jest.mock("../../storage/db", () => ({
  db: {
    insert: () => ({
      values: (v: unknown) => {
        inserted.push(v);
        return { catch: () => undefined };
      },
    }),
  },
}));

const START = 1_700_000_000_000;
const { batteryGuardian } = require("../batteryGuardian") as typeof import("../batteryGuardian");

const snap = (rpm: number, voltage: number): VehicleSnapshot => ({ timestamp: START, rpm, voltage });
const step = (rpm: number, voltage: number, at: number) =>
  batteryGuardian.evaluate(snap(rpm, voltage), { ...emptyCareContext(START), now: START + at });

it("records a crank even when the sample before running is mid-crank", () => {
  step(0, 12.6, 0);
  step(0, 12.6, 1000);
  step(120, 9.8, 2000); // cranking: 50-200 rpm, voltage sagged
  step(900, 13.9, 3000); // running
  expect(inserted).toHaveLength(1);
  expect((inserted[0] as { minVoltage: number }).minVoltage).toBeCloseTo(9.8);
});
