import React from "react";
import { StyleSheet } from "react-native";
import Animated, { ZoomIn, useReducedMotion } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { withAlpha } from "@/design/tokens";

export function StatusBadge({ visible }: { visible: boolean }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  if (!visible) return null;
  return (
    <Animated.View
      entering={reduce ? undefined : ZoomIn.duration(200)}
      accessibilityLabel={t("dashboard.badge.normal")}
      style={[styles.badge, { backgroundColor: withAlpha(colors.semNominal, 0.18), borderColor: colors.semNominal }]}
    >
      <MaterialCommunityIcons name="check" size={13} color={colors.semNominal} />
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  badge: { width: 20, height: 20, borderRadius: 10, borderWidth: 1, alignItems: "center", justifyContent: "center" },
});
