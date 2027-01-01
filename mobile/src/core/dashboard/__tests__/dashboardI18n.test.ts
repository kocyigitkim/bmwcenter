import en from "../../../i18n/locales/en.json";
import tr from "../../../i18n/locales/tr.json";
import { DASH_CATEGORIES, METRIC_SPEC, categoryLabelKey } from "../dashboardCategories";

const keys = [
  ...Object.values(METRIC_SPEC).map((s) => s.labelKey),
  ...DASH_CATEGORIES.map(categoryLabelKey),
  "dashboard.category.a11y", "brand.wordmark.quick", "brand.wordmark.car", "header.connected", "header.alerts",
  "dashboard.hero.noVehicle", "dashboard.hero.addVehicleHint", "dashboard.hero.openGarage", "dashboard.hero.linkLive",
  "dashboard.hero.linkWaiting", "dashboard.hero.linkOffline", "dashboard.hero.protocol", "dashboard.driveButton",
  "dashboard.gauge.idle", "dashboard.gauge.engineOff", "dashboard.badge.normal", "dashboard.diag.neverScanned",
  "dashboard.diag.codes", "dashboard.diag.milOn", "dashboard.diag.lastScan", "unit.km", "unit.mi",
];

describe("dashboard i18n keys", () => {
  it.each(keys)("%s", (k) => {
    for (const d of [en, tr] as Record<string, string>[]) {
      expect(typeof d[k]).toBe("string");
      expect(d[k].length).toBeGreaterThan(0);
    }
  });
});
