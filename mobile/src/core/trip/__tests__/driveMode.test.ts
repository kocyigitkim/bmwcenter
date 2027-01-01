import { shouldAutoOpenDriveMode, pickDriveAlert } from "../driveMode";
import type { ActiveAlert } from "../../alerts/alertTypes";
import en from "../../../i18n/locales/en.json";
import tr from "../../../i18n/locales/tr.json";

const alert = (id: string, severity: ActiveAlert["severity"]): ActiveAlert => ({ id, title: id, severity });

describe("shouldAutoOpenDriveMode", () => {
  it("opens when a trip starts from idle", () => {
    expect(shouldAutoOpenDriveMode("idle", "recording", true)).toBe(true);
  });

  it("opens when a trip starts from armed", () => {
    expect(shouldAutoOpenDriveMode("armed", "recording", true)).toBe(true);
  });

  it("does not reopen when a paused trip resumes", () => {
    expect(shouldAutoOpenDriveMode("paused", "recording", true)).toBe(false);
  });

  it("does not fire while already recording", () => {
    expect(shouldAutoOpenDriveMode("recording", "recording", true)).toBe(false);
  });

  it("respects the setting being off", () => {
    expect(shouldAutoOpenDriveMode("idle", "recording", false)).toBe(false);
  });

  it("does not open when only armed", () => {
    expect(shouldAutoOpenDriveMode("idle", "armed", true)).toBe(false);
  });
});

describe("pickDriveAlert", () => {
  it("prefers a critical alert over an earlier warning", () => {
    const picked = pickDriveAlert([alert("w", "warning"), alert("c", "critical")]);
    expect(picked?.id).toBe("c");
  });

  it("returns the first warning when there is no critical alert", () => {
    const picked = pickDriveAlert([alert("i", "info"), alert("w1", "warning"), alert("w2", "warning")]);
    expect(picked?.id).toBe("w1");
  });

  it("ignores info alerts", () => {
    expect(pickDriveAlert([alert("i", "info")])).toBeUndefined();
  });

  it("returns undefined for an empty list", () => {
    expect(pickDriveAlert([])).toBeUndefined();
  });
});

describe("driveMode locale keys", () => {
  const keys = ["title", "open", "entryHint", "exit", "noVehicle", "autoOpen", "autoOpenHint"];

  it.each([
    ["en", en],
    ["tr", tr],
  ])("%s defines every driveMode key as a non-empty string", (_name, locale) => {
    const table = locale as Record<string, unknown>;
    for (const key of keys) {
      const value = table[`driveMode.${key}`];
      expect(typeof value).toBe("string");
      expect((value as string).length).toBeGreaterThan(0);
    }
  });
});
