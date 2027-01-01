import React, { Children } from "react";
import { ScrollView, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";
import Animated, { useReducedMotion } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useRouter } from "expo-router";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, DSSpace, ITALIC_NUM } from "@/design/tokens";
import { AmbientBackground } from "./AmbientBackground";
import { TopScrim } from "./EdgeScrim";
import { IconButton } from "./IconButton";
import { useTabBarSpace } from "./FloatingTabBar";
import { entering } from "./motion";

/** Screen title row: optional back button, bold italic title, optional right-hand actions. */
export function ScreenHeader({ title, subtitle, back, onBack, right }: { title: string; subtitle?: string; back?: boolean; onBack?: () => void; right?: React.ReactNode }) {
  const { colors } = useTheme();
  const router = useRouter();
  const { t } = useTranslation();
  return (
    <View style={styles.header}>
      {(back || onBack) && <IconButton icon="chevron-left" accessibilityLabel={t("common.back", { defaultValue: "Back" })} onPress={onBack ?? (() => router.back())} />}
      <View style={styles.headerText}>
        <Text style={[styles.title, ITALIC_NUM, { color: colors.contentPrimary }]} numberOfLines={1} adjustsFontSizeToFit accessibilityRole="header">{title}</Text>
        {!!subtitle && <Text style={{ color: colors.contentSecondary, fontSize: DSFont.label }} numberOfLines={2}>{subtitle}</Text>}
      </View>
      {right}
    </View>
  );
}

/**
 * Common screen frame: canvas, the ambient aurora, a status-bar scrim, a header and a scrolling column whose
 * children enter one after another. `tab` reserves room for the floating tab bar.
 */
export function Screen({ title, subtitle, back, right, tab, scroll = true, ambient = true, children, contentStyle, footer }: {
  title?: string; subtitle?: string; back?: boolean; right?: React.ReactNode; tab?: boolean; scroll?: boolean; ambient?: boolean;
  children?: React.ReactNode; contentStyle?: StyleProp<ViewStyle>; footer?: React.ReactNode;
}) {
  const { colors } = useTheme();
  const insets = useSafeAreaInsets();
  const tabSpace = useTabBarSpace();
  const reduce = useReducedMotion();
  const top = insets.top + DSSpace.s3;
  const header = title ? <ScreenHeader title={title} subtitle={subtitle} back={back} right={right} /> : null;
  const bottom = tab ? tabSpace : Math.max(insets.bottom, DSSpace.s4) + DSSpace.s6;
  return (
    <View style={[styles.root, { backgroundColor: colors.canvas }]}>
      {ambient && !tab && <AmbientBackground />}
      {scroll ? (
        <ScrollView
          contentContainerStyle={[{ paddingTop: top, paddingBottom: bottom, paddingHorizontal: DSSpace.screenEdge, gap: DSSpace.cardGap }, contentStyle]}
          keyboardShouldPersistTaps="handled"
        >
          {header}
          {Children.toArray(children).map((c, i) => (
            <Animated.View key={i} entering={entering(Math.min(i + 1, 8), reduce)}>{c}</Animated.View>
          ))}
        </ScrollView>
      ) : (
        <View style={[{ flex: 1, paddingTop: top, paddingHorizontal: DSSpace.screenEdge, gap: DSSpace.cardGap }, contentStyle]}>
          {header}
          {children}
        </View>
      )}
      {footer}
      {!tab && <TopScrim />}
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1 },
  header: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3, marginBottom: DSSpace.s2 },
  headerText: { flex: 1 },
  title: { fontSize: DSFont.screenTitle },
});
