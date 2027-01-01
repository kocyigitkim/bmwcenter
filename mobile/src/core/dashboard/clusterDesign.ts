export type ClusterDesignId = "klasik" | "merkez" | "pist" | "yay" | "retro" | "gece" | "verim" | "uclu";

export const CLUSTER_DESIGNS: ClusterDesignId[] = ["klasik", "merkez", "pist", "yay", "retro", "gece", "verim", "uclu"];

export const DEFAULT_CLUSTER_DESIGN: ClusterDesignId = "klasik";

export function parseClusterDesign(raw: string | undefined): ClusterDesignId {
  return CLUSTER_DESIGNS.find((d) => d === raw) ?? DEFAULT_CLUSTER_DESIGN;
}

export function stepDesign(id: ClusterDesignId, dir: 1 | -1): ClusterDesignId {
  const n = CLUSTER_DESIGNS.length;
  return CLUSTER_DESIGNS[(CLUSTER_DESIGNS.indexOf(id) + dir + n) % n];
}

export const nameKey = (id: ClusterDesignId) => `cluster.design.${id}`;
export const descKey = (id: ClusterDesignId) => `cluster.design.${id}.desc`;
