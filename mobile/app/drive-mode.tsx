import React from "react";
import { View, Text, Pressable, StyleSheet } from "react-native";
import { useRouter } from "expo-router";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { StatusBar } from "expo-status-bar";
import { useKeepAwake } from "expo-keep-awake";
import { colorsFor, semanticColorKey, withAlpha, DSSpace, DSRadius } from "@/design/tokens";
import { MetricFormatter } from "@/design/metricFormatter";
import { Formatters, unavailable } from "@/design/formatters";
import * as GZ from "@/design/gaugeZone";
import * as DM from "@/core/dashboard/dashMetrics";
import { useOBDStore } from "@/core/obd/obdService";
import { isStale } from "@/core/obd/vehicleSnapshot";
import { useAppSettings } from "@/core/settings/appSettings";
import { useTripRecorder } from "@/core/trip/tripRecorder";
import { pickDriveAlert } from "@/core/trip/driveMode";
import { useAlertEngine } from "@/core/alerts/alertEngine";
import { useCareCoordinator } from "@/core/care/careCoordinator";
import { useLiveClock } from "@/hooks/useLiveClock";
import { useIsStale } from "@/core/obd/freshness";
import { StaleTint } from "@/components/ui";

const C = colorsFor("dark");

/** Glanceable, large-type view for use while driving. Always dark, screen kept awake. */
export default function DriveModeScreen() {
  useKeepAwake();
  const { t } = useTranslation();
  const router = useRouter();
  const insets = useSafeAreaInsets();
  const snapshot = useOBDStore((s) => s.snapshot);
  const connection = useOBDStore((s) => s.connection);
  const settings = useAppSettings();
  const state = useTripRecorder((s) => s.state);
  const live = useTripRecorder((s) => s.live);
  const stickyAlerts = useAlertEngine((s) => s.stickyAlerts);
  const activeAlerts = useAlertEngine((s) => s.activeAlerts);
  const activeChips = useCareCoordinator((s) => s.activeChips);

  const alert = pickDriveAlert([...stickyAlerts, ...activeAlerts, ...activeChips]);
  const isActive = state.kind === "recording" || state.kind === "paused";
  const now = useLiveClock(1000);
  const connected = connection.status === "connected";
  const hasData = connected && !isStale(snapshot);

  const speedStale = useIsStale(hasData ? ["speedKmh"] : undefined);
  const coolantStale = useIsStale(hasData ? ["coolantC"] : undefined);
  const fuelStale = useIsStale(hasData ? ["fuelLevelPct"] : undefined);

  const speed = hasData ? DM.displaySpeed(snapshot.speedKmh, settings) : undefined;
  const coolant = hasData ? DM.displayTemp(snapshot.coolantC, settings) : undefined;
  const fuel = hasData ? snapshot.fuelLevelPct : undefined;

  const coolantColor =
    coolant != null
      ? C[semanticColorKey[GZ.semanticFor(coolant, GZ.coolantZones(settings.temperatureUnit === "celsius"))]]
      : C.contentPrimary;
  const fuelColor = fuel != null ? C[semanticColorKey[GZ.semanticFor(fuel, GZ.fuelZones())]] : C.contentPrimary;

  const alertColor = alert?.severity === "critical" ? C.semCritical : C.semAttention;
  const durationS = live.startedAt != null ? (now - live.startedAt) / 1000 : live.durationS;
  const isPaused = state.kind === "paused";

  return (
    <View
      style={[
        styles.root,
        {
          backgroundColor: C.canvas,
          paddingTop: insets.top + DSSpace.s3,
          paddingBottom: insets.bottom + DSSpace.s3,
        },
      ]}
    >
      <StatusBar style="light" />

      <View style={styles.statusRow}>
        <View style={styles.statusItem}>
          <View style={[styles.dot, { backgroundColor: connected ? C.semNominal : C.contentTertiary }]} />
          <Text style={[styles.statusText, { color: connected ? C.contentPrimary : C.contentTertiary }]}>
            {t(connected ? "connection.connected" : "connection.disconnected")}
          </Text>
        </View>
        {isActive && (
          <View style={styles.statusItem}>
            <View style={[styles.dot, { backgroundColor: isPaused ? C.contentTertiary : C.semNominal }]} />
            <Text style={[styles.statusText, { color: C.contentSecondary }]}>
              {t(isPaused ? "trip.live.paused" : "trip.live.recording")}
            </Text>
          </View>
        )}
      </View>

      {alert && (
        <View style={[styles.banner, { backgroundColor: withAlpha(alertColor, 0.2), borderColor: alertColor }]}>
          <MaterialCommunityIcons
            name={alert.severity === "critical" ? "alert-octagon" : "alert"}
            size={32}
            color={alertColor}
          />
          <Text style={[styles.bannerText, { color: C.contentPrimary }]} numberOfLines={2}>
            {alert.title}
          </Text>
        </View>
      )}

      <View style={styles.hero}>
        <StaleTint stale={speedStale} radius={DSRadius.tile} />
        <Text style={styles.heroValue} adjustsFontSizeToFit numberOfLines={1} minimumFontScale={0.5}>
          {hasData ? MetricFormatter.speed(speed ?? 0) : unavailable()}
        </Text>
        <Text style={[styles.heroUnit, { color: C.accent }]}>{t(DM.speedUnitKey(settings))}</Text>
        {!hasData && <Text style={[styles.noVehicle, { color: C.contentSecondary }]}>{t("driveMode.noVehicle")}</Text>}
      </View>

      <View style={styles.row}>
        <Readout
          label={t("metric.coolant")}
          value={coolant != null ? MetricFormatter.temperature(coolant) : unavailable()}
          unit={t(DM.tempUnitKey(settings))}
          color={coolantColor}
          stale={coolantStale}
        />
        <Readout
          label={t("metric.fuelLevel")}
          value={fuel != null ? MetricFormatter.fuelLevel(fuel) : unavailable()}
          unit={t("unit.percent")}
          color={fuelColor}
          stale={fuelStale}
        />
      </View>

      {isActive && (
        <View style={styles.row}>
          <Readout label={t("trip.duration")} value={MetricFormatter.liveDuration(durationS)} />
          <Readout label={t("trip.distance")} value={Formatters.distance(live.distanceKm, settings)} />
        </View>
      )}

      <Pressable
        accessibilityRole="button"
        onPress={() => (router.canGoBack() ? router.back() : router.replace("/(tabs)"))}
        style={styles.exit}
      >
        <MaterialCommunityIcons name="close" size={30} color={C.accent} />
        <Text style={[styles.exitText, { color: C.contentPrimary }]}>{t("driveMode.exit")}</Text>
      </Pressable>
    </View>
  );
}

function Readout({ label, value, unit, color, stale }: { label: string; value: string; unit?: string; color?: string; stale?: boolean }) {
  return (
    <View style={styles.tile}>
      {stale !== undefined && <StaleTint stale={stale} radius={DSRadius.tile} />}
      <Text style={styles.tileLabel} numberOfLines={1}>
        {label}
      </Text>
      <Text
        style={[styles.tileValue, { color: color ?? C.contentPrimary }]}
        adjustsFontSizeToFit
        numberOfLines={1}
        minimumFontScale={0.5}
      >
        {value}
      </Text>
      {unit ? <Text style={styles.tileUnit}>{unit}</Text> : null}
    </View>
  );
}

const styles = StyleSheet.create({
  root: {
    flex: 1,
    paddingHorizontal: DSSpace.screenEdge,
  },
  statusRow: {
    flexDirection: "row",
    justifyContent: "space-between",
    alignItems: "center",
    minHeight: 32,
  },
  statusItem: {
    flexDirection: "row",
    alignItems: "center",
    gap: DSSpace.s2,
  },
  dot: {
    width: 12,
    height: 12,
    borderRadius: 6,
  },
  statusText: {
    fontSize: 18,
    fontWeight: "600",
  },
  banner: {
    flexDirection: "row",
    alignItems: "center",
    gap: DSSpace.s3,
    minHeight: 72,
    borderRadius: DSRadius.tile,
    borderWidth: 2,
    paddingHorizontal: DSSpace.s4,
    paddingVertical: DSSpace.s3,
    marginTop: DSSpace.s3,
  },
  bannerText: {
    flex: 1,
    fontSize: 22,
    fontWeight: "700",
  },
  hero: {
    flex: 1,
    alignItems: "center",
    justifyContent: "center",
  },
  heroValue: {
    width: "100%",
    textAlign: "center",
    fontSize: 160,
    fontWeight: "800",
    fontStyle: "italic",
    fontVariant: ["tabular-nums"],
    color: C.contentPrimary,
  },
  heroUnit: {
    fontSize: 28,
    fontWeight: "600",
  },
  noVehicle: {
    fontSize: 22,
    marginTop: DSSpace.s3,
  },
  row: {
    flexDirection: "row",
    gap: DSSpace.cardGap,
    marginBottom: DSSpace.cardGap,
  },
  tile: {
    flex: 1,
    backgroundColor: C.surface1,
    borderRadius: DSRadius.tile,
    padding: DSSpace.s5,
  },
  tileLabel: {
    fontSize: 20,
    fontWeight: "600",
    color: C.contentSecondary,
  },
  tileValue: {
    fontSize: 56,
    fontWeight: "800",
    fontStyle: "italic",
    fontVariant: ["tabular-nums"],
  },
  tileUnit: {
    fontSize: 20,
    color: C.contentSecondary,
  },
  exit: {
    height: 76,
    borderRadius: DSRadius.tile,
    backgroundColor: C.surface2,
    borderWidth: 1,
    borderColor: C.accent,
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    gap: DSSpace.s3,
  },
  exitText: {
    fontSize: 22,
    fontWeight: "700",
  },
});
