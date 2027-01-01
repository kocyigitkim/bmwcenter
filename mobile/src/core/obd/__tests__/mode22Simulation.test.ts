import { MODE22_TABLE } from "../mode22Table";
import { driveState, encodeMode22, mode22Bytes, mode22Model } from "../transports/mode22Simulation";
import { mode22Defs, mode22Platform } from "../mode22";

describe("Mode 22 simulation", () => {
  test("every table DID has a model and encodes within its type's range, over a whole drive", () => {
    for (let t = 0; t <= 600; t += 7) {
      const s = driveState(t);
      for (const r of MODE22_TABLE) {
        expect(mode22Model(r.did, s)).toBeDefined();
        const bytes = mode22Bytes(r.did, s)!;
        expect(bytes).toHaveLength(r.size);
        expect(bytes.every((b) => b >= 0 && b <= 255)).toBe(true);
      }
    }
  });

  test("it agrees with the Mode 01 drive state, and the decoded values are plausible", () => {
    const s = driveState(15);
    const decode = (did: number) => {
      const d = mode22Defs("bmwF30N13").find((x) => x.did === did)!;
      return d.decode(mode22Bytes(did, s)!)!;
    };
    expect(decode(0x4807)).toBeCloseTo(s.rpm, 0);
    expect(decode(0x4ab1)).toBeCloseTo(s.speedKmh, 0);
    expect(decode(0x4300)).toBeCloseTo(s.coolant, 0);
    expect(decode(0x4205)).toBeGreaterThanOrEqual(decode(0x4201) - 10);
    expect(decode(0x4436)).toBeCloseTo(decode(0x586f) + decode(0x4201), -1);
  });

  test("values are clamped, not wrapped", () => {
    expect(encodeMode22(0x4300, 1e6)).toEqual([255]);
    expect(encodeMode22(0x4600, -1e6)).toEqual([0x80, 0x00]);
  });
});

describe("Mode 22 enablement", () => {
  test("the simulator always gets the N13 table; a real adapter follows the profile", () => {
    expect(mode22Platform({ simulated: true, pidPack: "universal", vehiclePlatform: "universal" })).toBe("bmwF30N13");
    expect(mode22Platform({ simulated: false, pidPack: "universal", vehiclePlatform: "universal" })).toBe("universal");
    expect(mode22Platform({ simulated: false, pidPack: "bmwFSeries", vehiclePlatform: "universal" })).toBe("bmwFSeries");
    expect(mode22Platform({ simulated: false, pidPack: "universal", vehiclePlatform: "bmwF30N13" })).toBe("bmwF30N13");
    expect(mode22Defs(mode22Platform({ simulated: true, pidPack: "universal", vehiclePlatform: "universal" }))).toHaveLength(68);
  });
});
