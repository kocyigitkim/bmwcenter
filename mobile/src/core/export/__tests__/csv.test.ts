jest.mock("expo-file-system", () => ({ File: class {}, Paths: {} }));
import { buildMode22CSV } from "../csvExporter";

it("exports Mode 22 samples as ts ISO, did hex, name, value, unit, raw", () => {
  const csv = buildMode22CSV([{ ts: 0, did: 0x4402, value: 90.25, raw: "00B8" }], () => ({ name: "Oil temperature", unit: "°C" }));
  expect(csv.split("\n")).toEqual(["ts,did,name,value,unit,raw", '1970-01-01T00:00:00.000Z,4402,"Oil temperature",90.25,"°C",00B8']);
});
