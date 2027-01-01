import { useCallback, useMemo, useState } from "react";
import { useFocusEffect } from "expo-router";
import { useTranslation } from "react-i18next";
import { useOBDStore } from "@/core/obd/obdService";
import { useAppSettings } from "@/core/settings/appSettings";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import { useLiveClock } from "@/hooks/useLiveClock";
import { hasLiveData, type MetricCtx } from "@/core/dashboard/dashboardCategories";

/** Focus-gated snapshot subscription, same pattern as useClusterModel. */
export function useDashboardData() {
  const { t } = useTranslation();
  const [snapshot, setSnapshot] = useState(() => useOBDStore.getState().snapshot);
  const [focused, setFocused] = useState(true);
  useFocusEffect(
    useCallback(() => {
      setFocused(true);
      setSnapshot(useOBDStore.getState().snapshot);
      const unsub = useOBDStore.subscribe((s) => setSnapshot(s.snapshot));
      return () => {
        unsub();
        setFocused(false);
      };
    }, [])
  );
  const now = useLiveClock(focused ? 1000 : null); // re-evaluates staleness when updates stop
  const connected = useOBDStore((s) => s.connection.status === "connected");
  const settings = useAppSettings();
  const profile = useVehicleProfile();
  const redlineRpm = profile.redlineRpm;
  const idleRpm = profile.idleRpmNominal;

  // eslint-disable-next-line react-hooks/exhaustive-deps
  return useMemo(() => {
    const hasData = hasLiveData(connected, snapshot);
    const ctx: MetricCtx = { snapshot, hasData, settings, redlineRpm, idleRpm, t };
    return { snapshot, connected, hasData, ctx };
  }, [snapshot, connected, settings, redlineRpm, idleRpm, t, now]);
}
