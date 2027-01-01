import React from "react";
import { StyleSheet, Text, View } from "react-native";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSGlow, withAlpha } from "@/design/tokens";
import { PressableScale } from "./PressableScale";

type MCIName = keyof typeof MaterialCommunityIcons.glyphMap;

export function GlowButton({ label, icon, onPress, size = "md", accessibilityLabel }: {
  label: string; icon?: MCIName; onPress: () => void; size?: "sm" | "md"; accessibilityLabel?: string;
}) {
  const { colors, scheme } = useTheme();
  return (
    <PressableScale
      accessibilityRole="button"
      accessibilityLabel={accessibilityLabel ?? label}
      onPress={onPress}
      style={[
        styles.btn,
        {
          height: size === "sm" ? 34 : 46,
          backgroundColor: colors.glassBottom,
          shadowColor: colors.accent,
          shadowOpacity: 0.5 * DSGlow.strength[scheme],
        },
      ]}
    >
      <View style={[styles.inner, { backgroundColor: withAlpha(colors.accent, 0.16), borderColor: colors.accent }]}>
        {icon && <MaterialCommunityIcons name={icon} size={16} color={colors.accent} />}
        <Text style={[styles.label, { color: colors.contentPrimary }]}>{label}</Text>
      </View>
    </PressableScale>
  );
}

const styles = StyleSheet.create({
  btn: {
    borderRadius: 999, alignSelf: "flex-start", shadowRadius: 10, shadowOffset: { width: 0, height: 0 },
  },
  inner: {
    flex: 1, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 6, paddingHorizontal: 14,
    borderRadius: 999, borderWidth: 1,
  },
  label: { fontSize: 13, fontWeight: "700" },
});
