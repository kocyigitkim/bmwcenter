import React, { useMemo, useState } from "react";
import { View, Text, FlatList, StyleSheet, TextInput } from "react-native";
import { AmbientBackground, GlassCard, ScreenHeader, SectionHeader, TopScrim } from "@/components/ui";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTranslation } from "react-i18next";
import { useRouter } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { useAppSettings } from "@/core/settings/appSettings";
import { allEntries, bmwEntries } from "@/core/obd/dtcCatalog";

export default function DTCCatalogScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const languageCode = useAppSettings((s) => s.languageCode);
  const [query, setQuery] = useState("");

  const all = useMemo(() => allEntries(languageCode), [languageCode]);
  const bmw = useMemo(() => bmwEntries(languageCode), [languageCode]);
  const q = query.trim().toUpperCase();
  const filtered = useMemo(() => {
    if (!q) return [];
    return all.filter((e) => e.code.includes(q) || e.summary.toUpperCase().includes(q)).slice(0, 200);
  }, [all, q]);

  const listData = q ? filtered : bmw;

  return (
    <View style={{ flex: 1, backgroundColor: colors.canvas }}>
      <AmbientBackground />
      <FlatList
        data={listData}
        keyExtractor={(item) => item.code}
        keyboardShouldPersistTaps="handled"
        ListHeaderComponent={
          <View style={{ gap: DSSpace.cardGap, marginBottom: DSSpace.s2 }}>
            <ScreenHeader back title={t("dtc.catalog.title")} />
            <GlassCard padding={DSSpace.s3}>
              <View style={styles.searchBox}>
                <MaterialCommunityIcons name="magnify" size={18} color={colors.contentTertiary} />
                <TextInput
                  value={query}
                  onChangeText={setQuery}
                  placeholder={t("dtc.catalog.search")}
                  placeholderTextColor={colors.contentTertiary}
                  selectionColor={colors.accent}
                  autoCapitalize="characters"
                  style={{ color: colors.contentPrimary, flex: 1 }}
                />
              </View>
            </GlassCard>
            <SectionHeader title={q ? t("dtc.catalog.results") : t("dtc.catalog.bmwSection")} />
          </View>
        }
        contentContainerStyle={{ paddingHorizontal: DSSpace.screenEdge, paddingTop: insets.top + DSSpace.s3, gap: DSSpace.s2, paddingBottom: DSSpace.s8 }}
        renderItem={({ item }) => (
          <GlassCard padding={14} onPress={() => router.push(`/dtc/${item.code}`)} accessibilityLabel={`${item.code}. ${item.summary}`}>
            <View style={{ flexDirection: "row", alignItems: "center", gap: 6 }}>
              <Text style={[ITALIC_NUM, { color: colors.contentPrimary, fontSize: 16 }]}>{item.code}</Text>
              {item.bmw && (
                <View style={[styles.badge, { backgroundColor: withAlpha(colors.accent, 0.2) }]}>
                  <Text style={{ color: colors.accent, fontSize: 10, fontWeight: "700" }}>BMW</Text>
                </View>
              )}
            </View>
            <Text style={{ color: colors.contentSecondary, fontSize: 13, marginTop: 2 }} numberOfLines={2}>
              {item.summary}
            </Text>
          </GlassCard>
        )}
      />
      <TopScrim />
    </View>
  );
}

const styles = StyleSheet.create({
  searchBox: { flexDirection: "row", alignItems: "center", gap: 8 },
  badge: { paddingHorizontal: 6, paddingVertical: 1, borderRadius: 999 },
});
