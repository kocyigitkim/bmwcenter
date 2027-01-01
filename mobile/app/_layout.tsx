import "@/polyfills";
import "@/i18n";
import React, { useEffect, useRef, useState } from "react";
import { Stack, useRouter } from "expo-router";
import { useReducedMotion } from "react-native-reanimated";
import { SafeAreaProvider } from "react-native-safe-area-context";
import { StatusBar } from "expo-status-bar";
import { ThemeProvider, useTheme } from "@/design/theme";
import { bootstrapDatabase, migrateDatabase } from "@/core/storage/db";
import { initSimulationScope } from "@/core/session/simulation";
import { useGarage } from "@/core/vehicle/useGarage";
import { useAppSettings } from "@/core/settings/appSettings";
import { tripRepository } from "@/core/storage/tripRepository";
import { shouldShowOnboarding } from "@/core/onboarding/onboardingState";
import { maintenanceNotifier } from "@/core/maintenance/maintenanceNotifier";
import { publishWidgetState } from "@/core/widget/widgetPublisher";
import { useWidgetPublisher } from "@/core/widget/useWidgetPublisher";
import { useAlertEngineRunner } from "@/core/alerts/useAlertEngineRunner";
import { useTripRecorderRunner } from "@/core/trip/useTripRecorderRunner";
import { useCareCoordinatorRunner } from "@/core/care/useCareCoordinatorRunner";
import { useFuelPriceRunner } from "@/core/fuel/useFuelPriceRunner";
import { useAutoConnectRunner } from "@/core/obd/useAutoConnectRunner";
import { useTripNotificationRunner } from "@/core/notifications/useTripNotificationRunner";
import { useCloudSyncRunner } from "@/core/cloud/useCloudSyncRunner";
import { BackgroundPermissionSheet } from "@/components/BackgroundPermissionSheet";
import { ScreenErrorBoundary } from "@/components/ScreenErrorBoundary";
import { tripNotification } from "@/core/notifications/tripNotification";
import { CareFullScreenAlert } from "@/components/CareFullScreenAlert";
import { TripSummaryCardModal } from "@/components/TripSummaryCardModal";
import { stackTransitionOptions } from "@/design/motion";

// Must be registered before any trip starts its foreground-service notification.
// Module scope of the root layout runs once, ahead of all screens.
tripNotification.registerForegroundService();

/**
 * Sends a genuinely new install through setup once.
 *
 * The check runs against the data, not just the flag: the flag did not exist
 * for anyone who installed an earlier build, and ambushing them with a wizard
 * on top of two years of history would be worse than never showing it.
 */
function useOnboardingRedirect() {
  const router = useRouter();
  const completedAt = useAppSettings((s) => s.onboardingCompletedAt);
  const set = useAppSettings((s) => s.set);
  const vehicles = useGarage((s) => s.vehicles);
  const garageReady = useGarage((s) => s.ready);
  const decided = useRef(false);

  useEffect(() => {
    if (decided.current || !garageReady) return;
    decided.current = true;

    (async () => {
      const trips = await tripRepository.recentTrips(1).catch(() => []);
      const signals = {
        completedAt,
        hasTrips: trips.length > 0,
        hasDescribedVehicle: vehicles.some((v) => !v.isSeeded),
        hasPairedAdapter: useAppSettings.getState().lastAdapterId != null,
      };
      if (shouldShowOnboarding(signals)) {
        router.replace("/onboarding");
      } else if (completedAt == null) {
        // Remember that this install was already set up, so the check does not
        // have to be made again on every launch.
        set("onboardingCompletedAt", Date.now());
      }
    })().catch(() => undefined);
  }, [completedAt, garageReady, router, set, vehicles]);
}

function RootStack() {
  const { scheme } = useTheme();
  const reduceMotion = useReducedMotion();
  useOnboardingRedirect();
  useAlertEngineRunner();
  useTripRecorderRunner();
  useCareCoordinatorRunner();
  useFuelPriceRunner();
  useAutoConnectRunner();
  useTripNotificationRunner();
  useCloudSyncRunner();
  useWidgetPublisher();
  return (
    <>
      <StatusBar style={scheme === "dark" ? "light" : "dark"} />
      {/* Wraps the whole navigator: a screen that throws while rendering would
          otherwise unmount the tree and leave a white screen with no way back. */}
      <ScreenErrorBoundary>
        <Stack screenOptions={stackTransitionOptions(reduceMotion)} />
      </ScreenErrorBoundary>
      <BackgroundPermissionSheet />
      <CareFullScreenAlert />
      <TripSummaryCardModal />
    </>
  );
}

export default function RootLayout() {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    // Simulation decides which store everything below reads and writes.
    initSimulationScope();
    bootstrapDatabase();
    migrateDatabase();
    // The garage decides which vehicle every query is scoped to, so nothing may
    // render until it has loaded.
    useGarage
      .getState()
      .load()
      // Intervals are scoped to the active vehicle, so this waits for the garage.
      .then(() => {
        maintenanceNotifier.watchGarage();
        publishWidgetState(Date.now(), true).catch(() => undefined);
        return maintenanceNotifier.check();
      })
      .catch(() => undefined)
      .finally(() => setReady(true));
  }, []);

  if (!ready) return null;

  return (
    <SafeAreaProvider>
      <ThemeProvider>
        <RootStack />
      </ThemeProvider>
    </SafeAreaProvider>
  );
}
