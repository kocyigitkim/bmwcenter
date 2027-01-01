import { CLUSTER_DESIGNS, DEFAULT_CLUSTER_DESIGN, parseClusterDesign, stepDesign } from "../clusterDesign";

describe("clusterDesign", () => {
  it("parses ids with default fallback", () => {
    expect(parseClusterDesign("pist")).toBe("pist");
    expect(parseClusterDesign("nope")).toBe(DEFAULT_CLUSTER_DESIGN);
    expect(parseClusterDesign(undefined)).toBe(DEFAULT_CLUSTER_DESIGN);
  });
  it("wraps stepping", () => {
    const last = CLUSTER_DESIGNS[CLUSTER_DESIGNS.length - 1];
    expect(stepDesign(last, 1)).toBe(CLUSTER_DESIGNS[0]);
    expect(stepDesign(CLUSTER_DESIGNS[0], -1)).toBe(last);
  });
  it("has 8 unique ids", () => {
    expect(CLUSTER_DESIGNS).toHaveLength(8);
    expect(new Set(CLUSTER_DESIGNS).size).toBe(8);
  });
});
