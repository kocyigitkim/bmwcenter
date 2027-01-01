import React from "react";
import { StyleSheet, Text, View } from "react-native";
import Animated, { useReducedMotion } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { GlassCard } from "./GlassCard";
import { entering } from "./motion";
import { useIsStale } from "@/core/obd/freshness";

type MCIName = keyof typeof MaterialCommunityIcons.glyphMap;

export function InfoRowCard({ icon, title, subtitle, onPress, decoration = "none", index = 0, fields }: {
  icon: MCIName; title: string; subtitle: string; onPress: () => void; decoration?: "road" | "none"; index?: number;
  /** Snapshot fields the subtitle value comes from; the card tints when one is stale. */
  fields?: string[];
}) {
  const stale = useIsStale(fields);
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  return (
    <Animated.View entering={entering(index, reduce)}>
      <GlassCard decoration={decoration} padding={14} onPress={onPress} stale={fields ? stale : undefined} accessibilityLabel={`${title}. ${subtitle}`}>
        <View style={styles.row}>
          <View style={[styles.circle, { backgroundColor: colors.dialFace, borderColor: colors.glassEdge }]}>
            <MaterialCommunityIcons name={icon} size={22} color={colors.accent} />
          </View>
          <View style={styles.text}>
            <Text style={[styles.title, { color: colors.contentPrimary }]}>{title}</Text>
            {!!subtitle && <Text style={[styles.sub, { color: colors.contentSecondary }]} numberOfLines={1}>{subtitle}</Text>}
          </View>
          <MaterialCommunityIcons name="chevron-right" size={20} color={colors.contentSecondary} />
        </View>
      </GlassCard>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", alignItems: "center", gap: 12 },
  circle: { width: 44, height: 44, borderRadius: 22, borderWidth: 1, alignItems: "center", justifyContent: "center" },
  text: { flex: 1 },
  title: { fontSize: 16, fontWeight: "700" },
  sub: { fontSize: 13, marginTop: 2 },
});
