import { storage } from "../../settings/appSettings";
import { setScope } from "../../session/scope";
import { scopedKey, scopedStorage } from "../scopedStorage";

beforeEach(() => {
  storage.clearAll();
  setScope({ simulated: false, vehicleId: "A" });
});

it("keys per vehicle", () => {
  expect(scopedKey("x", "A")).toBe("x.v.A");
  expect(scopedKey("x")).toBe("x");
  scopedStorage.set("x", "1");
  expect(storage.getString("x.v.A")).toBe("1");
});

it("keeps simulated writes and removals in memory, reads fall through, memory clears", () => {
  scopedStorage.set("x", "real");
  setScope({ simulated: true });
  expect(scopedStorage.getString("x")).toBe("real");
  scopedStorage.set("x", "sim");
  expect(scopedStorage.getString("x")).toBe("sim");
  scopedStorage.remove("x");
  expect(scopedStorage.getString("x")).toBeUndefined();
  expect(storage.getString("x.v.A")).toBe("real");
  setScope({ simulated: false });
  expect(scopedStorage.getString("x")).toBe("real");
});
