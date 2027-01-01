import React, { useMemo } from "react";
import { StyleSheet, View, useWindowDimensions } from "react-native";
import Animated, { useReducedMotion } from "react-native-reanimated";
import { useRouter, useIsFocused } from "expo-router";
import { useTranslation } from "react-i18next";
import { DSSpace } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { useTripRepositorySummary } from "@/hooks/useTripRepositorySummary";
import { buildMetric, categoryLayout, type DashCategory, type MetricCtx } from "@/core/dashboard/dashboardCategories";
import { GlowGauge, InfoRowCard, MetricGrid, entering } from "@/components/ui";

export function MetricsPanel({ category, ctx }: { category: DashCategory; ctx: MetricCtx }) {
  const { t } = useTranslation();
  const router = useRouter();
  const reduce = useReducedMotion();
  const focused = useIsFocused();
  const { width } = useWindowDimensions();
  const currencyCode = useAppSettings((s) => s.currencyCode);
  const isTurbo = useAppSettings((s) => s.isTurbo);
  const layout = categoryLayout(category, { isTurbo });
  const summary = useTripRepositorySummary("today", 5000, focused && layout.dailyFuel);

  const gauges = useMemo(() => layout.gauges?.map((id) => buildMetric(id, ctx)), [layout.gauges, ctx]);
  const cards = useMemo(() => layout.cards.map((id) => buildMetric(id, ctx)), [layout.cards, ctx]);
  const size = (width - 2 * DSSpace.screenEdge - DSSpace.cardGap) / 2;

  const subtitle = `${Formatters.liters(summary.fuelUsedL)} · ${
    summary.fuelUsedL > 0
      ? t("dashboard.dailyFuel.avgCost", { value: Formatters.currency(summary.estimatedCost, currencyCode) })
      : t("dashboard.dailyFuel.noSpend")
  }`;

  return (
    <View style={styles.wrap}>
      {gauges && (
        <Animated.View entering={entering(3, reduce)} style={[styles.gauges, { zIndex: 1 }]}>
          {gauges.map((g, i) => (
            <GlowGauge key={g.id} size={size} metric={g} delayIndex={i} />
          ))}
        </Animated.View>
      )}
      <MetricGrid metrics={cards} />
      {layout.dailyFuel && (
        <InfoRowCard
          icon="gas-station"
          decoration="road"
          index={8}
          title={t("dashboard.dailyFuel.title")}
          subtitle={subtitle}
          onPress={() => router.push("/(tabs)/fuel")}
        />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { paddingHorizontal: DSSpace.screenEdge, gap: DSSpace.cardGap },
  gauges: { flexDirection: "row", gap: DSSpace.cardGap },
});
