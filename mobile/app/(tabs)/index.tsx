import React, { useState } from "react";
import { useTabBarSpace } from "@/components/ui/FloatingTabBar";
import { View, Text, ScrollView, StyleSheet, Pressable } from "react-native";
import Animated, { FadeIn, useReducedMotion } from "react-native-reanimated";
import { useRouter } from "expo-router";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { MOTION } from "@/design/motion";
import { useOBDStore } from "@/core/obd/obdService";
import { useAppSettings } from "@/core/settings/appSettings";
import { useGarage } from "@/core/vehicle/useGarage";
import { useAlertEngine } from "@/core/alerts/alertEngine";
import { useCareCoordinator } from "@/core/care/careCoordinator";
import { vehicleHeroText } from "@/core/dashboard/heroText";
import { DASH_CATEGORIES, CATEGORY_ICON, categoryLabelKey, categoryLayout, type DashCategory } from "@/core/dashboard/dashboardCategories";
import { AlertChipRow } from "@/components/AlertChipRow";
import { ActiveTripStrip } from "@/components/ActiveTripStrip";
import { CalibrationPromptCard } from "@/components/CalibrationPromptCard";
import { BrandHeader, GlassCard, IconButton, SegmentedCategoryBar, StatusPill, VehicleHero, entering, useAmbientMotion } from "@/components/ui";
import { useDashboardData } from "@/components/dashboard/useDashboardData";
import { MetricsPanel } from "@/components/dashboard/MetricsPanel";
import { useLiveOdometerKm } from "@/core/vehicle/liveOdometer";
import { Formatters } from "@/design/formatters";
import { DiagnosticsPanel } from "@/components/dashboard/DiagnosticsPanel";

export default function DashboardScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const router = useRouter();
  const insets = useSafeAreaInsets();
  const tabSpace = useTabBarSpace();
  const reduce = useReducedMotion();
  const ambient = useAmbientMotion();
  const connection = useOBDStore((s) => s.connection);
  const devices = useOBDStore((s) => s.devices);
  const connect = useOBDStore((s) => s.connect);
  const disconnect = useOBDStore((s) => s.disconnect);
  const autoConnect = useOBDStore((s) => s.autoConnect);
  const settings = useAppSettings();
  const vehicles = useGarage((s) => s.vehicles);
  const activeId = useGarage((s) => s.activeId);
  const alertCount = useAlertEngine((s) => s.activeAlerts.length + s.stickyAlerts.length);
  const careCount = useCareCoordinator((s) => s.activeChips.length);
  const { connected, hasData, ctx } = useDashboardData();
  const [category, setCategory] = useState<DashCategory>("overview");

  // Transport selection and auto-connect/reconnect are driven by useAutoConnectRunner
  // in the root layout.

  const active = vehicles.find((v) => v.id === activeId);
  const hero = vehicleHeroText({
    garageName: active?.name,
    garageSeeded: active?.isSeeded,
    settingsName: settings.vehicleName,
    make: settings.vehicleMake,
    model: settings.vehicleModel,
    engineCode: settings.vehicleEngineCode,
    year: settings.vehicleYear,
  });
  const odometerKm = useLiveOdometerKm(active);
  const odometerText = odometerKm != null && odometerKm > 0 ? Formatters.distance(odometerKm, settings) : "";
  const busy = connection.status === "scanning" || connection.status === "connecting";
  const layout = categoryLayout(category, { isTurbo: settings.isTurbo });
  const items = DASH_CATEGORIES.map((c) => ({
    key: c,
    label: t(categoryLabelKey(c)),
    icon: CATEGORY_ICON[c] as keyof typeof MaterialCommunityIcons.glyphMap,
  }));

  return (
    <ScrollView
      contentContainerStyle={{ paddingTop: insets.top + DSSpace.s3, paddingBottom: tabSpace, gap: DSSpace.s3 }}
    >
      <Animated.View entering={entering(0, reduce)} style={styles.pad}>
        <BrandHeader
          right={
            <>
              <StatusPill
                status={connected ? "connected" : busy ? "busy" : "off"}
                simulated={settings.useMockAdapter}
                onPress={() => (connected ? disconnect() : autoConnect())}
              />
              <IconButton
                icon="bell-outline"
                accessibilityLabel={t("header.alerts")}
                badge={alertCount + careCount > 0}
                onPress={() => router.push("/health")}
              />
            </>
          }
        />
      </Animated.View>

      <AlertChipRow />

      {connection.status === "error" && (
        <View style={styles.pad}>
          <GlassCard>
            <Text style={{ color: colors.semAttention }}>
              {t(`connection.error.${connection.message}`, {
                defaultValue: t("connection.error.generic", { message: connection.message }),
              })}
            </Text>
          </GlassCard>
        </View>
      )}

      {!connected && devices.length > 0 && (
        <View style={styles.pad}>
          <GlassCard>
            <Text style={{ color: colors.contentSecondary, marginBottom: DSSpace.s2 }}>{t("connection.chooseAdapter")}</Text>
            {devices.map((d) => (
              <Pressable key={d.id} onPress={() => connect(d.id)} style={styles.deviceRow}>
                <MaterialCommunityIcons name="bluetooth" size={18} color={colors.accent} />
                <Text style={{ color: colors.contentPrimary, marginLeft: DSSpace.s2 }}>{d.name ?? d.id}</Text>
              </Pressable>
            ))}
          </GlassCard>
        </View>
      )}

      <Animated.View entering={entering(1, reduce)}>
        <VehicleHero
          title={hero.title ?? t("dashboard.hero.noVehicle")}
          subtitle={hero.title ? [hero.subtitle, odometerText].filter(Boolean).join(" · ") : t("dashboard.hero.addVehicleHint")}
          link={!connected ? "off" : hasData ? "live" : "waiting"}
          deviceName={connection.status === "connected" ? connection.deviceName : undefined}
          onTitlePress={() => router.push("/garage")}
          onDrivePress={() => router.push("/drive-mode")}
        />
      </Animated.View>

      <ActiveTripStrip />

      <CalibrationPromptCard />

      <Animated.View entering={entering(2, reduce)} style={[styles.pad, { zIndex: 1 }]}>
        <SegmentedCategoryBar
          items={items}
          value={category}
          onChange={(k) => setCategory(k as DashCategory)}
          breathing={ambient}
          accessibilityLabel={t("dashboard.category.a11y")}
        />
      </Animated.View>

      <Animated.View key={category} entering={reduce ? undefined : FadeIn.duration(MOTION.duration.crossfade)} style={{ gap: DSSpace.s3 }}>
        {layout.panel === "metrics" && <MetricsPanel category={category} ctx={ctx} />}
        {layout.panel === "diagnostics" && <DiagnosticsPanel ctx={ctx} />}
      </Animated.View>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  pad: { paddingHorizontal: DSSpace.screenEdge },
  deviceRow: { flexDirection: "row", alignItems: "center", paddingVertical: 8 },
});
