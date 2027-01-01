import React from "react";
import { StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, withTiming } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, ITALIC_NUM } from "@/design/tokens";
import type { MetricView } from "@/core/dashboard/dashboardCategories";
import { GlassCard } from "./GlassCard";
import { ProgressBar } from "./ProgressBar";
import { StatusBadge } from "./StatusBadge";
import { entering } from "./motion";
import { useIsStale } from "@/core/obd/freshness";
import { zoneColor } from "./zoneColor";

export function MetricCard({ metric, highlight, index }: { metric: MetricView; highlight?: boolean; index: number }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  const stale = useIsStale(metric.hasValue ? metric.fields : undefined);
  const zc = zoneColor(colors, metric.semantic);
  const valueStyle = useAnimatedStyle(() => ({ color: withTiming(zc ?? colors.contentPrimary, { duration: 300 }) }));
  return (
    <Animated.View entering={entering(4 + index, reduce)} style={[styles.cell, highlight && { zIndex: 1 }]}>
      <GlassCard decoration="wave" glow={highlight || !!zc} glowColor={zc} breathe={metric.semantic === "critical"} style={styles.card} padding={14} stale={stale}>
        <View style={styles.top}>
          <MaterialCommunityIcons name={metric.icon as keyof typeof MaterialCommunityIcons.glyphMap} size={18} color={zc ?? colors.contentSecondary} />
          <Text style={[styles.label, { color: colors.contentPrimary }]} numberOfLines={1} adjustsFontSizeToFit minimumFontScale={0.75}>{t(metric.labelKey)}</Text>
        </View>
        <View style={styles.badge}><StatusBadge visible={metric.badge} /></View>
        <View style={styles.valueRow}>
          <Animated.Text style={[styles.value, ITALIC_NUM, valueStyle]} numberOfLines={1}>{metric.text}</Animated.Text>
          {metric.hasValue && !!metric.unit && <Text style={[styles.unit, { color: colors.contentSecondary }]}>{metric.unit}</Text>}
        </View>
        {metric.progress && <ProgressBar frac={metric.frac} semantic={metric.semantic} zones={metric.zones} delayIndex={index} />}
      </GlassCard>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  cell: { flex: 1 },
  card: { minHeight: 96, gap: 6 },
  top: { flexDirection: "row", alignItems: "center", gap: 8, paddingRight: 22 },
  label: { fontSize: 13, fontWeight: "600", flexShrink: 1 },
  badge: { position: "absolute", top: 10, right: 10 },
  valueRow: { flexDirection: "row", alignItems: "baseline", gap: 4 },
  value: { fontSize: DSFont.cardValue },
  unit: { fontSize: DSFont.cardUnit, fontWeight: "400" },
});
