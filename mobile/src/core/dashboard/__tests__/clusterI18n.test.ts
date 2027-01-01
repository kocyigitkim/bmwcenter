import en from "../../../i18n/locales/en.json";
import tr from "../../../i18n/locales/tr.json";
import { CLUSTER_DESIGNS } from "../clusterDesign";

const keys = [
  ...CLUSTER_DESIGNS.flatMap((id) => [`cluster.design.${id}`, `cluster.design.${id}.desc`]),
  "cluster.picker.title", "cluster.pickerHint", "cluster.prev", "cluster.next", "cluster.a11y",
  "cluster.label.fuel", "cluster.label.coolant", "cluster.label.temp", "cluster.label.oil", "cluster.label.boost",
  "cluster.label.battery", "cluster.label.rpm", "cluster.label.rpmScale", "cluster.label.rpmRetro", "cluster.label.trip",
  "cluster.label.average", "cluster.label.instant", "cluster.label.eco", "cluster.label.power",
  "cluster.merkez.footer", "cluster.night.allNormal", "cluster.night.more",
  ...["coolant", "oil", "voltage", "fuel"].map((k) => `cluster.night.warn.${k}`),
  "dashboard.widgets.title", "dashboard.widgets.show", "dashboard.widgets.hide",
];

describe("cluster i18n keys", () => {
  it.each(keys)("%s", (k) => {
    for (const d of [en, tr] as Record<string, string>[]) {
      expect(typeof d[k]).toBe("string");
      expect(d[k].length).toBeGreaterThan(0);
    }
  });
});
