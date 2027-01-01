import { create } from "zustand";
import type { Mode22Result, Mode22Stats, Mode22Status } from "./mode22";

/** Latest raw Mode 22 results per DID id. Only the raw screen subscribes, so the dashboard never re-renders for it. */
interface Mode22RawState {
  results: Record<string, Mode22Result>;
  status: Mode22Status;
  lastError?: string;
  /** Set once the ECU or adapter refused the 2C request (`7F 2C xx` / `?`). */
  dynamicRefused?: string;
  stats?: Mode22Stats;
  /** True while the raw screen is open: every DID is polled (budget 4). */
  forceAll: boolean;
  setForceAll: (v: boolean) => void;
}

export const useMode22Store = create<Mode22RawState>((set) => ({
  results: {},
  status: { state: "idle" },
  forceAll: false,
  setForceAll: (forceAll) => set({ forceAll }),
}));
