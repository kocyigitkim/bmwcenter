import React from "react";
import { Image, StyleSheet, Text, View } from "react-native";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, DSGlow, withAlpha } from "@/design/tokens";

export function BrandHeader({ right }: { right?: React.ReactNode }) {
  const { t } = useTranslation();
  const { colors, scheme } = useTheme();
  return (
    <View style={styles.row}>
      <View style={styles.brand}>
        <Image source={require("../../../assets/icon.png")} style={styles.logo} />
        <Text style={styles.word}>
          <Text style={{ color: colors.contentPrimary }}>{t("brand.wordmark.quick")}</Text>
          <Text
            style={{
              color: colors.accent,
              textShadowColor: withAlpha(colors.accent, 0.6 * DSGlow.strength[scheme]),
              textShadowRadius: 8,
              textShadowOffset: { width: 0, height: 0 },
            }}
          >
            {t("brand.wordmark.car")}
          </Text>
        </Text>
      </View>
      <View style={styles.right}>{right}</View>
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  brand: { flexDirection: "row", alignItems: "center", gap: 8 },
  logo: { width: 34, height: 34, borderRadius: 9 },
  word: { fontSize: DSFont.wordmark, fontWeight: "800", fontStyle: "italic", letterSpacing: -0.3 },
  right: { flexDirection: "row", alignItems: "center", gap: 8 },
});
