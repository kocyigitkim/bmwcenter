import React from "react";
import { StyleSheet, View } from "react-native";
import { DSSpace } from "@/design/tokens";
import { unavailable } from "@/design/formatters";
import type { MetricView } from "@/core/dashboard/dashboardCategories";
import { MetricCard } from "./MetricCard";

export function MetricGrid({ metrics }: { metrics: MetricView[] }) {
  const rows: MetricView[][] = [];
  for (let i = 0; i < metrics.length; i += 2) rows.push(metrics.slice(i, i + 2));
  return (
    <View style={styles.grid}>
      {rows.map((row, r) => (
        <View key={row[0].id} style={styles.row}>
          {row.map((m, c) => (
            <MetricCard key={m.id} metric={m} index={r * 2 + c} highlight={r === 0 && c === 0 && m.text !== unavailable()} />
          ))}
          {row.length === 1 && <View style={{ flex: 1 }} />}
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  grid: { gap: DSSpace.cardGap },
  row: { flexDirection: "row", gap: DSSpace.cardGap, alignItems: "stretch" },
});
