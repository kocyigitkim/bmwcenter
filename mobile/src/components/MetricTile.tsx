import React, { useMemo } from "react";
import { View, Text, StyleSheet } from "react-native";
import { Canvas, Path, Skia } from "@shopify/react-native-skia";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, DSFont, ITALIC_NUM } from "@/design/tokens";
import { GlassCard, ProgressBar } from "@/components/ui";
import { semanticFor, type GaugeZone } from "@/design/gaugeZone";
import { unavailable } from "@/design/formatters";

export type MetricTileVariant = "value" | "valueBar" | "valueTrend" | "empty";

interface Props {
  label: string;
  icon: keyof typeof MaterialCommunityIcons.glyphMap;
  valueText?: string;
  unit: string;
  variant?: MetricTileVariant;
  emptyReason?: string;
  progress?: number;
  zones?: GaugeZone[];
  range?: [number, number];
  value?: number;
  trend?: number[];
  stale?: boolean;
}

const MIN_HEIGHT: Record<MetricTileVariant, number> = {
  value: 112,
  valueBar: 132,
  valueTrend: 148,
  empty: 84,
};

export function MetricTile({
  label,
  icon,
  valueText,
  unit,
  variant = "value",
  emptyReason,
  progress,
  zones = [],
  range = [0, 100],
  value,
  trend = [],
  stale = false,
}: Props) {
  const { colors } = useTheme();

  return (
    <GlassCard padding={DSSpace.s4} style={[styles.container, { minHeight: MIN_HEIGHT[variant] }]} stale={stale}>
      <View style={styles.header}>
        <MaterialCommunityIcons name={icon} size={15} color={colors.contentSecondary} />
        <Text style={[styles.label, { color: colors.contentSecondary }]} numberOfLines={1}>
          {label}
        </Text>
      </View>

      {variant === "empty" ? (
        <Text style={[styles.emptyText, { color: colors.contentTertiary }]}>
          {emptyReason ?? unavailable()}
        </Text>
      ) : (
        <>
          <Text style={[styles.value, ITALIC_NUM, { color: colors.contentPrimary }]} numberOfLines={1}>
            {valueText ?? unavailable()}
          </Text>
          <Text style={[styles.unit, { color: colors.contentSecondary }]} numberOfLines={1}>
            {unit}
          </Text>
          {variant === "valueBar" && progress != null && (
            <StatusBar progress={progress} zones={zones} value={value} range={range} />
          )}
          {variant === "valueTrend" && <MiniSparkline values={trend} />}
        </>
      )}
    </GlassCard>
  );
}

function StatusBar({
  progress,
  zones,
  value,
  range,
}: {
  progress: number;
  zones: GaugeZone[];
  value?: number;
  range: [number, number];
}) {
  const semantic = value == null ? "nominal" : semanticFor(value, zones);
  return <ProgressBar frac={Math.min(Math.max(progress, 0), 1)} semantic={semantic} width="100%" />;
}

function MiniSparkline({ values, height = 24 }: { values: number[]; height?: number }) {
  const { colors } = useTheme();
  const path = useMemo(() => {
    if (values.length < 2) return null;
    const minV = Math.min(...values);
    const maxV = Math.max(...values);
    const span = Math.max(maxV - minV, 0.001);
    const p = Skia.Path.Make();
    values.forEach((v, i) => {
      const x = (i / (values.length - 1)) * 200;
      const y = height * (1 - (v - minV) / span);
      if (i === 0) p.moveTo(x, y);
      else p.lineTo(x, y);
    });
    return p;
  }, [values, height]);

  return (
    <Canvas style={{ height, marginTop: 4, width: "100%" }}>
      {path && <Path path={path} style="stroke" strokeWidth={1.5} strokeCap="round" strokeJoin="round" color={colors.accent} />}
    </Canvas>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, justifyContent: "flex-start" },
  header: { flexDirection: "row", alignItems: "center", gap: 6, marginBottom: DSSpace.s2 },
  label: { fontSize: DSFont.label, fontWeight: "500", flexShrink: 1 },
  value: { fontSize: DSFont.metricXL },
  unit: { fontSize: DSFont.unit, fontWeight: "500" },
  emptyText: { fontSize: DSFont.caption },
});
