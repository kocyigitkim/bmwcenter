import React from "react";
import { StyleSheet, View } from "react-native";
import Animated, { useAnimatedStyle, withTiming } from "react-native-reanimated";
import { useTheme } from "@/design/theme";
import { DSGlow, withAlpha, type SemanticColor } from "@/design/tokens";
import { MOTION } from "@/design/motion";
import type { ZoneBand } from "@/core/dashboard/dashboardCategories";
import { useAnimatedFraction } from "./motion";
import { zoneColor } from "./zoneColor";

const DURATIONS = { mount: MOTION.duration.progressMount, update: MOTION.duration.progressUpdate };

export function ProgressBar({ frac, semantic, zones, delayIndex = 0, fill: fillColor, width = "78%" }: {
  frac: number; semantic: SemanticColor; zones?: ZoneBand[]; delayIndex?: number; fill?: string; width?: `${number}%`;
}) {
  const { colors } = useTheme();
  const p = useAnimatedFraction(frac, { delay: delayIndex * MOTION.stagger, durations: DURATIONS });
  const fill = fillColor ?? zoneColor(colors, semantic) ?? colors.accent;
  const style = useAnimatedStyle(() => ({
    width: `${p.value * 100}%`,
    backgroundColor: withTiming(fill, { duration: MOTION.duration.crossfade + 80 }),
    shadowColor: fill,
  }));
  return (
    <View style={[styles.track, { width, backgroundColor: withAlpha(colors.contentPrimary, 0.08) }]}>
      {!!zones?.length && (
        <View style={styles.zones} pointerEvents="none">
          {zones.map((z, i) => (
            <View
              key={i}
              style={{
                position: "absolute", top: 0, bottom: 0, left: `${z.from * 100}%`, width: `${(z.to - z.from) * 100}%`,
                backgroundColor: withAlpha(zoneColor(colors, z.semantic) ?? colors.accent, 0.3),
              }}
            />
          ))}
        </View>
      )}
      <Animated.View style={[styles.fill, { shadowOpacity: DSGlow.haloMax, shadowRadius: 6, shadowOffset: { width: 0, height: 0 } }, style]} />
    </View>
  );
}

const styles = StyleSheet.create({
  track: { height: 5, borderRadius: 3, width: "78%" },
  zones: { ...StyleSheet.absoluteFill, borderRadius: 3, overflow: "hidden" },
  fill: { height: 5, borderRadius: 3 },
});
