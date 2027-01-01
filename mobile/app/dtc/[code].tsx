import React from "react";
import { View, Text, StyleSheet } from "react-native";
import { Screen, GlassCard, Section, ListRow } from "@/components/ui";
import { useLocalSearchParams, useRouter } from "expo-router";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { withAlpha } from "@/design/tokens";
import { useAppSettings } from "@/core/settings/appSettings";
import { entryFor, summaryFor } from "@/core/obd/dtcCatalog";
import { guidanceText } from "@/core/obd/dtcGuidance";

export default function DTCDetailScreen() {
  const { code, status } = useLocalSearchParams<{ code: string; status?: string }>();
  const { t } = useTranslation();
  const { colors } = useTheme();
  const router = useRouter();
  const languageCode = useAppSettings((s) => s.languageCode);

  const entry = entryFor(code ?? "");
  const summary = summaryFor(code ?? "", languageCode) ?? t("dtc.manufacturerSpecific");
  const severity = entry?.severity ?? "medium";
  const severityColor = severity === "high" ? colors.semCritical : severity === "low" ? colors.semNominal : colors.semAttention;

  return (
    <Screen back title={code ?? ""}>
      <View style={styles.badgeRow}>
        {status ? <Badge text={status} color={colors.contentSecondary} /> : null}
        <Badge text={severity} color={severityColor} />
        {entry?.systemKey ? <Badge text={t(entry.systemKey, { defaultValue: entry.system })} color={colors.contentSecondary} /> : null}
      </View>

      <Text style={[styles.summary, { color: colors.contentSecondary }]}>{summary}</Text>

      <GlassCard glow glowColor={severityColor}>
        <Text style={{ color: colors.contentPrimary, fontWeight: "700", marginBottom: 6 }}>{t("dtc.guidance.title")}</Text>
        <Text style={{ color: colors.contentSecondary }}>{guidanceText(entry?.system, entry?.severity)}</Text>
      </GlassCard>

      {status ? (
        <Section>
          <ListRow icon="camera-outline" title={t("freezeFrame.title")} onPress={() => router.push(`/freeze-frame/${code}`)} />
        </Section>
      ) : null}
    </Screen>
  );
}

function Badge({ text, color }: { text: string; color: string }) {
  return (
    <View style={[styles.badge, { backgroundColor: withAlpha(color, 0.15), borderColor: withAlpha(color, 0.6) }]}>
      <Text style={{ color, fontSize: 12, fontWeight: "600" }}>{text}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  badgeRow: { flexDirection: "row", flexWrap: "wrap", gap: 8 },
  badge: { paddingHorizontal: 10, paddingVertical: 3, borderRadius: 999, borderWidth: 1 },
  summary: { fontSize: 15 },
});
