import React from "react";
import { StyleSheet } from "react-native";
import Animated, { ZoomIn, useReducedMotion } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { PressableScale } from "./PressableScale";

type MCIName = keyof typeof MaterialCommunityIcons.glyphMap;

export function IconButton({ icon, onPress, accessibilityLabel, badge, size = 40 }: {
  icon: MCIName; onPress: () => void; accessibilityLabel: string; badge?: boolean; size?: number;
}) {
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  return (
    <PressableScale
      accessibilityRole="button"
      accessibilityLabel={accessibilityLabel}
      onPress={onPress}
      style={[styles.btn, { width: size, height: size, borderRadius: size / 2, backgroundColor: colors.glassBottom, borderColor: colors.glassEdge }]}
    >
      <MaterialCommunityIcons name={icon} size={20} color={colors.contentPrimary} />
      {badge && (
        <Animated.View
          entering={reduce ? undefined : ZoomIn.duration(200)}
          style={[styles.badge, { backgroundColor: colors.semCritical, borderColor: colors.canvas }]}
        />
      )}
    </PressableScale>
  );
}

const styles = StyleSheet.create({
  btn: { alignItems: "center", justifyContent: "center", borderWidth: 1 },
  badge: { position: "absolute", top: 8, right: 9, width: 8, height: 8, borderRadius: 4, borderWidth: 1.5 },
});
