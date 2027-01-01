import React, { useCallback, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import { useFocusEffect, useRouter } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { lastReadiness } from "@/core/health/healthRepository";
import { useAlertEngine } from "@/core/alerts/alertEngine";
import { buildMetric, categoryLayout, type MetricCtx } from "@/core/dashboard/dashboardCategories";
import { GlassCard, GlowButton, InfoRowCard, MetricGrid, StatusBadge } from "@/components/ui";

export function DiagnosticsPanel({ ctx }: { ctx: MetricCtx }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const router = useRouter();
  const [readiness, setReadiness] = useState(lastReadiness);
  useFocusEffect(useCallback(() => setReadiness(lastReadiness()), []));
  const newDtc = useAlertEngine((s) => [...s.stickyAlerts, ...s.activeAlerts].find((a) => a.id === "dtc.new"));

  const clean = readiness != null && (readiness.dtcCount ?? 0) === 0 && !readiness.milOn;
  const date = readiness ? new Intl.DateTimeFormat(undefined, { dateStyle: "short" }).format(readiness.at) : "";
  const metrics = categoryLayout("diagnostics", { isTurbo: false }).cards.map((id) => buildMetric(id, ctx));

  return (
    <View style={styles.wrap}>
      <GlassCard>
        <View style={styles.head}>
          <MaterialCommunityIcons name="engine-outline" size={22} color={colors.accent} />
          <Text style={[styles.title, { color: colors.contentPrimary }]}>{t("insights.dtc")}</Text>
          <StatusBadge visible={clean} />
        </View>
        {!readiness && <Text style={[styles.line, { color: colors.contentSecondary }]}>{t("dashboard.diag.neverScanned")}</Text>}
        {clean && <Text style={[styles.line, { color: colors.contentSecondary }]}>{t("scan.noIssues")}</Text>}
        {readiness && (readiness.dtcCount ?? 0) > 0 && (
          <Text style={[styles.line, { color: colors.semCritical }]}>{t("dashboard.diag.codes", { count: readiness.dtcCount })}</Text>
        )}
        {readiness?.milOn && <Text style={[styles.line, { color: colors.semCritical }]}>{t("dashboard.diag.milOn")}</Text>}
        {newDtc && <Text style={[styles.line, { color: colors.semCritical }]}>{newDtc.title}</Text>}
        {readiness && <Text style={[styles.line, { color: colors.contentTertiary }]}>{t("dashboard.diag.lastScan", { date })}</Text>}
        <View style={{ marginTop: DSSpace.s3 }}>
          <GlowButton size="md" label={t("scan.action")} icon="magnify-scan" onPress={() => router.push("/scan")} />
        </View>
      </GlassCard>
      <InfoRowCard icon="heart-pulse" title={t("health.title")} subtitle="" onPress={() => router.push("/health")} />
      <InfoRowCard icon="book-open-variant" title={t("settings.dtcCatalog")} subtitle="" onPress={() => router.push("/dtc-catalog")} />
      <InfoRowCard icon="code-braces" title={t("mode22Raw.title")} subtitle="" onPress={() => router.push("/mode22-raw")} />
      <MetricGrid metrics={metrics} />
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { paddingHorizontal: DSSpace.screenEdge, gap: DSSpace.cardGap },
  head: { flexDirection: "row", alignItems: "center", gap: 8, marginBottom: 6 },
  title: { fontSize: 16, fontWeight: "700", flex: 1 },
  line: { fontSize: 13, marginTop: 2 },
});
