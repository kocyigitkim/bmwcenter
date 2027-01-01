import { useEffect } from "react";
import { AppState } from "react-native";
import { useOBDStore } from "../obd/obdService";
import { useTripRecorder } from "./tripRecorder";
import { liveOdometer } from "../vehicle/liveOdometer";

/** Drives the trip-recording state machine and the live odometer off the live OBD snapshot stream. */
export function useTripRecorderRunner(): void {
  const snapshot = useOBDStore((s) => s.snapshot);
  const connection = useOBDStore((s) => s.connection);

  useEffect(() => {
    useTripRecorder.getState().handle(snapshot, connection);
    liveOdometer.onSnapshot(snapshot, connection, useOBDStore.getState().transport.isRealAdapter);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [snapshot]);

  // Pending km are saved when the app leaves the foreground.
  useEffect(() => {
    const sub = AppState.addEventListener("change", (state) => {
      if (state !== "active") void liveOdometer.flush();
    });
    return () => sub.remove();
  }, []);
}
