import { vehicleHeroText } from "../heroText";

const i = { settingsName: "", make: "", model: "", engineCode: "", year: 0 };

describe("vehicleHeroText", () => {
  it("user-named garage vehicle wins", () => {
    expect(vehicleHeroText({ ...i, garageName: "My M4", garageSeeded: false, settingsName: "x" }).title).toBe("My M4");
  });
  it("seeded falls back", () => {
    expect(vehicleHeroText({ ...i, garageName: "Car", garageSeeded: true, settingsName: "Named" }).title).toBe("Named");
    expect(vehicleHeroText({ ...i, garageSeeded: true, make: "BMW", model: "M4" }).title).toBe("BMW M4");
    expect(vehicleHeroText({ ...i, garageSeeded: true }).title).toBeUndefined();
  });
  it("subtitle", () => {
    expect(vehicleHeroText({ ...i, engineCode: "S58", year: 2026 }).subtitle).toBe("S58 · 2026");
    expect(vehicleHeroText({ ...i, engineCode: "S58" }).subtitle).toBe("S58");
    expect(vehicleHeroText(i).subtitle).toBeUndefined();
  });
});
