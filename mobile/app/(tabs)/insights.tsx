import React, { useCallback, useState } from "react";
import { View, StyleSheet, ActivityIndicator, Alert } from "react-native";
import { Screen, GlassCard, StatTile, Section, ListRow } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useFocusEffect, useRouter } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { tripRepository } from "@/core/storage/tripRepository";
import { useEffectivePricePerLiter } from "@/core/fuel/effectivePrice";
import { emptyDrivingSummary, type DrivingSummary } from "@/core/storage/models";
import * as Sharing from "expo-sharing";
import { buildMechanicReportPDF } from "@/core/export/mechanicReport";
import { ScoreRing } from "@/components/ScoreRing";
import type { ScoreBreakdown } from "@/core/analysis/drivingScorer";

export default function InsightsScreen() {
  const { t } = useTranslation();
  const settings = useAppSettings();
  const pricePerLiter = useEffectivePricePerLiter();
  const router = useRouter();
  const [summary, setSummary] = useState<DrivingSummary>(emptyDrivingSummary());
  const [latestBreakdown, setLatestBreakdown] = useState<ScoreBreakdown | undefined>();

  useFocusEffect(
    useCallback(() => {
      const end = Date.now();
      const start = end - 30 * 86400_000;
      tripRepository.summary({ start, end }, pricePerLiter).then(setSummary);
      tripRepository.recentTrips(1).then(([latest]) => {
        if (latest?.scoreBreakdownJSON) {
          try {
            setLatestBreakdown(JSON.parse(latest.scoreBreakdownJSON));
          } catch {
            setLatestBreakdown(undefined);
          }
        }
      });
    }, [pricePerLiter])
  );

  return (
    <Screen tab title={t("insights.title")} subtitle={t("insights.last30days")}>
      <GlassCard glow style={{ alignItems: "center" }}>
        <ScoreRing score={summary.avgScore} breakdown={latestBreakdown} />
      </GlassCard>

      <View style={styles.grid}>
        <StatTile label={t("insights.tripCount")} value={Formatters.number(summary.tripCount, 0)} style={styles.stat} />
        <StatTile label={t("trip.distance")} value={Formatters.distance(summary.distanceKm, settings)} style={styles.stat} />
        <StatTile label={t("unit.liter")} value={Formatters.liters(summary.fuelUsedL)} style={styles.stat} />
        <StatTile label={t("insights.idleFuel")} value={Formatters.liters(summary.idleFuelL)} style={styles.stat} />
        <StatTile label={t("trip.average")} value={Formatters.consumption(summary.avgL100 === 0 ? undefined : summary.avgL100, settings)} style={styles.stat} />
        <StatTile label={t("fuel.cost")} value={Formatters.currency(summary.estimatedCost, settings.currencyCode)} style={styles.stat} />
      </View>

      <Section>
        <ListRow icon="heart-pulse" title={t("health.title")} onPress={() => router.push("/health")} />
        <ListRow icon="chart-timeline-variant" title={t("trends.title")} onPress={() => router.push("/trends")} />
        <ListRow icon="briefcase-outline" title={t("mileage.title")} onPress={() => router.push("/mileage")} />
        <ListRow icon="calendar-month" title={t("insights.monthlyReport")} onPress={() => router.push("/monthly-report")} />
        <ListRow icon="wrench" title={t("insights.maintenance")} onPress={() => router.push("/maintenance")} />
        <ListRow icon="alert-circle-outline" title={t("insights.dtc")} onPress={() => router.push("/scan")} />
        <ListRow icon="battery-heart-variant" title={t("insights.batteryHealth")} onPress={() => router.push("/battery-health")} />
        <ListRow icon="timer-outline" title={t("insights.accelTest")} onPress={() => router.push("/accel-test")} />
        <MechanicReportRow />
      </Section>
    </Screen>
  );
}

/**
 * Builds the workshop report and hands it straight to the share sheet — the
 * point of the report is to leave the phone, so there is no screen in between.
 */
function MechanicReportRow() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [busy, setBusy] = useState(false);

  const generate = async () => {
    if (busy) return;
    setBusy(true);
    try {
      const uri = await buildMechanicReportPDF();
      if (!uri) {
        Alert.alert(t("report.failedTitle"), t("report.failedBody"));
        return;
      }
      if (await Sharing.isAvailableAsync()) await Sharing.shareAsync(uri);
    } finally {
      setBusy(false);
    }
  };

  return (
    <ListRow
      icon="file-document-outline"
      title={t("report.generate")}
      subtitle={busy ? t("report.generating") : t("report.generateHint")}
      onPress={busy ? undefined : generate}
      trailing={busy ? <ActivityIndicator size="small" color={colors.accent} /> : <MaterialCommunityIcons name="share-variant" size={18} color={colors.contentTertiary} />}
    />
  );
}

const styles = StyleSheet.create({
  grid: { flexDirection: "row", flexWrap: "wrap", gap: DSSpace.cardGap },
  stat: { flexGrow: 0, flexBasis: "47.5%" },
});
