import { create } from "zustand";
import { storage } from "../settings/appSettings";
import { parseClusterDesign, type ClusterDesignId } from "./clusterDesign";

const DESIGN_KEY = "dashboard.clusterDesign.v1";
const EXPANDED_KEY = "dashboard.widgetsExpanded.v1";

interface ClusterDesignState {
  design: ClusterDesignId;
  widgetsExpanded: boolean;
  setDesign: (id: ClusterDesignId) => void;
  setWidgetsExpanded: (expanded: boolean) => void;
}

export const useClusterDesign = create<ClusterDesignState>((set) => ({
  design: parseClusterDesign(storage.getString(DESIGN_KEY)),
  widgetsExpanded: storage.getBoolean(EXPANDED_KEY) ?? false,
  setDesign: (id) => {
    storage.set(DESIGN_KEY, id);
    set({ design: id });
  },
  setWidgetsExpanded: (expanded) => {
    storage.set(EXPANDED_KEY, expanded);
    set({ widgetsExpanded: expanded });
  },
}));
