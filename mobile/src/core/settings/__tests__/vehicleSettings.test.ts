import { storage, useAppSettings, settingStorageKey, migrateLegacyVehicleSettings, seedVehicleSettings } from "../appSettings";
import { setScope } from "../../session/scope";

beforeEach(() => {
  storage.clearAll();
  setScope({ simulated: false, vehicleId: undefined });
  useAppSettings.getState().reload();
});

it("builds per-vehicle keys only for vehicle settings", () => {
  expect(settingStorageKey("fuelType", "a")).toBe("settings.vehicle.a.fuelType");
  expect(settingStorageKey("fuelType")).toBe("settings.fuelType");
  expect(settingStorageKey("unitSystem", "a")).toBe("settings.unitSystem");
});

it("keeps each vehicle's settings apart and shares the rest", () => {
  setScope({ vehicleId: "A" });
  useAppSettings.getState().set("fuelType", "diesel");
  useAppSettings.getState().set("unitSystem", "imperial");
  setScope({ vehicleId: "B" });
  expect(useAppSettings.getState().fuelType).toBe("gasoline");
  expect(useAppSettings.getState().unitSystem).toBe("imperial");
  setScope({ vehicleId: "A" });
  expect(useAppSettings.getState().fuelType).toBe("diesel");
});

it("does not save learned values while simulated, and restores the real one", () => {
  setScope({ vehicleId: "A" });
  useAppSettings.getState().set("fuelCalibrationFactor", 1.1);
  setScope({ simulated: true });
  useAppSettings.getState().set("fuelCalibrationFactor", 1.2);
  expect(useAppSettings.getState().fuelCalibrationFactor).toBe(1.2);
  expect(storage.getString("settings.vehicle.A.fuelCalibrationFactor")).toBe("1.1");
  useAppSettings.getState().set("fuelType", "lpg");
  expect(storage.getString("settings.vehicle.A.fuelType")).toBe('"lpg"');
  setScope({ simulated: false });
  expect(useAppSettings.getState().fuelCalibrationFactor).toBe(1.1);
});

it("migrates legacy keys once without overwriting, and seeds only missing keys", () => {
  storage.set("settings.fuelType", '"diesel"');
  migrateLegacyVehicleSettings("A");
  storage.set("settings.fuelType", '"lpg"');
  migrateLegacyVehicleSettings("A");
  expect(storage.getString("settings.vehicle.A.fuelType")).toBe('"diesel"');
  expect(storage.getString("settings.fuelType")).toBe('"lpg"');
  seedVehicleSettings("A", { fuelType: "gasoline", tankCapacityL: 50 });
  expect(storage.getString("settings.vehicle.A.fuelType")).toBe('"diesel"');
  expect(storage.getString("settings.vehicle.A.tankCapacityL")).toBe("50");
});
