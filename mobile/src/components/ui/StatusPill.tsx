import React, { useEffect } from "react";
import { StyleSheet, Text } from "react-native";
import Animated, { Easing, cancelAnimation, useAnimatedStyle, useSharedValue, withRepeat, withTiming } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { PressableScale } from "./PressableScale";
import { useAmbientMotion } from "./motion";

export function StatusPill({ status, onPress, simulated }: { status: "connected" | "busy" | "off"; onPress: () => void; simulated?: boolean }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const ambient = useAmbientMotion();
  const pulse = useSharedValue(1);
  const pulsing = status === "busy" && ambient;
  useEffect(() => {
    if (pulsing) {
      pulse.value = 0.3;
      pulse.value = withRepeat(withTiming(1, { duration: 1000, easing: Easing.inOut(Easing.sin) }), -1, true);
    } else {
      cancelAnimation(pulse);
      pulse.value = 1;
    }
    return () => cancelAnimation(pulse);
  }, [pulsing, pulse]);
  const dotStyle = useAnimatedStyle(() => ({ opacity: pulse.value }));

  const color = simulated ? colors.semAttention : status === "connected" ? colors.semNominal : status === "busy" ? colors.semAttention : colors.contentTertiary;
  const label = simulated ? t("connection.simulated") : status === "connected" ? t("header.connected") : status === "busy" ? t("connection.scanning") : t("connection.disconnected");
  return (
    <PressableScale
      accessibilityRole="button"
      accessibilityLabel={label}
      onPress={onPress}
      style={[styles.pill, { backgroundColor: colors.glassBottom, borderColor: colors.glassEdge }]}
    >
      <Animated.View
        style={[styles.dot, { backgroundColor: color }, status === "connected" && { shadowColor: color, shadowOpacity: 0.9, shadowRadius: 4, shadowOffset: { width: 0, height: 0 } }, dotStyle]}
      />
      <Text style={[styles.label, { color: colors.contentPrimary }]}>{label}</Text>
      <MaterialCommunityIcons name={simulated ? "test-tube" : status === "off" ? "bluetooth-off" : "bluetooth"} size={16} color={colors.contentSecondary} />
    </PressableScale>
  );
}

const styles = StyleSheet.create({
  pill: { flexDirection: "row", alignItems: "center", gap: 6, height: 34, paddingHorizontal: 12, borderRadius: 17, borderWidth: 1 },
  dot: { width: 8, height: 8, borderRadius: 4 },
  label: { fontSize: 13, fontWeight: "600" },
});
