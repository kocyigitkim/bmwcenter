import React, { useEffect } from "react";
import { StyleSheet } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withTiming } from "react-native-reanimated";
import { useTheme } from "@/design/theme";
import { withAlpha } from "@/design/tokens";
import { MOTION } from "@/design/motion";

/** Half-transparent accent orange laid over a component whose value has not been read for over 10 s. */
export function StaleTint({ stale, radius }: { stale: boolean; radius: number }) {
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  const o = useSharedValue(stale ? 1 : 0);
  useEffect(() => {
    o.value = reduce ? (stale ? 1 : 0) : withTiming(stale ? 1 : 0, { duration: MOTION.duration.crossfade });
  }, [stale, reduce, o]);
  const style = useAnimatedStyle(() => ({ opacity: o.value }));
  return (
    <Animated.View
      pointerEvents="none"
      style={[StyleSheet.absoluteFill, { borderRadius: radius, backgroundColor: withAlpha(colors.accent, 0.5) }, style]}
    />
  );
}
