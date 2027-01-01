import { useEffect, useRef } from "react";
import { AppState } from "react-native";
import { getAuth, onAuthStateChanged, type User } from "@react-native-firebase/auth";
import { syncCloudBackup } from "./cloudBackup";
import { useGarage } from "../vehicle/useGarage";
import { useTripRecorder } from "../trip/tripRecorder";

const AUTO_SYNC_INTERVAL_MS = 15 * 60 * 1000;
const firebaseAuth = getAuth();

/** Syncs after sign-in/app resume, after a drive ends, and periodically while idle. */
export function useCloudSyncRunner(): void {
  const stateKind = useTripRecorder((state) => state.state.kind);
  const tripActive = stateKind === "recording" || stateKind === "paused";
  const userRef = useRef<User | null>(firebaseAuth.currentUser);
  const wasTripActive = useRef(tripActive);
  const lastSyncAt = useRef(0);
  const syncing = useRef(false);

  useEffect(() => {
    let mounted = true;

    const run = async (force = false) => {
      const user = userRef.current;
      if (!mounted || !user || tripActive || syncing.current) return;
      if (!force && Date.now() - lastSyncAt.current < AUTO_SYNC_INTERVAL_MS) return;

      syncing.current = true;
      try {
        await syncCloudBackup(user.uid);
        await useGarage.getState().load();
        lastSyncAt.current = Date.now();
      } catch {
        // Keep local driving and recording unaffected when Firebase is offline.
      } finally {
        syncing.current = false;
      }
    };

    const unsubscribe = onAuthStateChanged(firebaseAuth, (user) => {
      userRef.current = user;
      lastSyncAt.current = 0;
      if (user && AppState.currentState === "active") void run(true);
    });
    const appStateSubscription = AppState.addEventListener("change", (next) => {
      if (next === "active") void run(false);
    });
    const interval = setInterval(() => void run(false), AUTO_SYNC_INTERVAL_MS);

    return () => {
      mounted = false;
      unsubscribe();
      appStateSubscription.remove();
      clearInterval(interval);
    };
  }, [tripActive]);

  useEffect(() => {
    const endedTrip = wasTripActive.current && !tripActive;
    wasTripActive.current = tripActive;
    if (!endedTrip) return;

    const user = userRef.current;
    if (!user) return;
    void syncCloudBackup(user.uid)
      .then(() => useGarage.getState().load())
      .then(() => {
        lastSyncAt.current = Date.now();
      })
      .catch(() => undefined);
  }, [tripActive]);
}
