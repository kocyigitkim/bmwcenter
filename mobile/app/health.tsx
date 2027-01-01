import React, { useCallback, useState } from "react";
import { View, Text, StyleSheet, ActivityIndicator } from "react-native";
import { Screen, GlassCard, ProgressBar } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useFocusEffect } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { loadHealthReport } from "@/core/health/healthRepository";
import type { CategoryHealth, HealthGrade, HealthReport } from "@/core/health/healthScore";

type IconName = keyof typeof MaterialCommunityIcons.glyphMap;

const CATEGORY_ICON: Record<string, IconName> = {
  engine: "engine",
  cooling: "thermometer",
  fuelSystem: "gas-station",
  emissions: "leaf",
  battery: "car-battery",
  transmission: "cog",
};

export default function HealthScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [report, setReport] = useState<HealthReport | undefined>();
  const [loading, setLoading] = useState(true);

  useFocusEffect(
    useCallback(() => {
      let cancelled = false;
      setLoading(true);
      loadHealthReport()
        .then((r) => !cancelled && setReport(r))
        .catch(() => undefined)
        .finally(() => !cancelled && setLoading(false));
      return () => {
        cancelled = true;
      };
    }, [])
  );

  const gradeColor = (grade: HealthGrade) => {
    switch (grade) {
      case "good":
        return colors.semNominal;
      case "watch":
        return colors.semAttention;
      case "attention":
        return colors.semCritical;
      case "unknown":
        return colors.contentTertiary;
    }
  };

  return (
    <Screen back title={t("health.title")}>
      {loading && !report ? (
        <ActivityIndicator style={{ marginTop: DSSpace.s8 }} color={colors.accent} />
      ) : !report ? null : (
        <>
          <GlassCard glow glowColor={gradeColor(report.overallGrade)} style={{ alignItems: "center" }}>
            <Text style={[styles.heroScore, ITALIC_NUM, { color: gradeColor(report.overallGrade) }]}>
              {report.overallScore ?? "--"}
            </Text>
            <Text style={{ color: colors.contentSecondary, fontSize: 13 }}>
              {t(`health.grade.${report.overallGrade}`)}
            </Text>
            {report.unknownCount > 0 && (
              <Text style={{ color: colors.contentTertiary, fontSize: 12, marginTop: DSSpace.s2, textAlign: "center" }}>
                {t("health.unknownHint", { count: report.unknownCount })}
              </Text>
            )}
          </GlassCard>

          {report.categories.map((c) => (
            <CategoryCard key={c.category} category={c} color={gradeColor(c.grade)} />
          ))}

          <Text style={[styles.footnote, { color: colors.contentTertiary }]}>{t("health.footnote")}</Text>
        </>
      )}
    </Screen>
  );
}

function CategoryCard({ category, color }: { category: CategoryHealth; color: string }) {
  const { t } = useTranslation();
  const { colors } = useTheme();

  return (
    <GlassCard>
      <View style={styles.cardHeader}>
        <View style={[styles.icon, { backgroundColor: withAlpha(color, 0.14) }]}>
          <MaterialCommunityIcons name={CATEGORY_ICON[category.category] ?? "engine"} size={18} color={color} />
        </View>
        <View style={{ flex: 1 }}>
          <Text style={{ color: colors.contentPrimary, fontSize: 16, fontWeight: "700" }}>
            {t(`health.category.${category.category}`)}
          </Text>
          <Text style={{ color: colors.contentTertiary, fontSize: 11 }}>
            {t(`health.confidence.${category.confidence}`)}
          </Text>
        </View>
        <Text style={[ITALIC_NUM, { color, fontSize: 20 }]}>
          {category.score ?? "--"}
        </Text>
      </View>

      {category.score != null && (
        <View style={{ marginTop: DSSpace.s3 }}>
          <ProgressBar frac={category.score / 100} semantic="nominal" fill={color} width="100%" />
        </View>
      )}

      {category.evidence.length > 0 ? (
        category.evidence.map((e, i) => (
          <View key={`${e.key}-${i}`} style={styles.evidenceRow}>
            <MaterialCommunityIcons name="circle-small" size={18} color={colors.contentTertiary} />
            <Text style={{ color: colors.contentSecondary, fontSize: 13, flex: 1, lineHeight: 18 }}>
              {t(e.key, e.params)}
            </Text>
          </View>
        ))
      ) : (
        <Text style={{ color: colors.contentTertiary, fontSize: 12, marginTop: DSSpace.s2 }}>
          {t(category.grade === "unknown" ? "health.noBasis" : "health.noFindings")}
        </Text>
      )}
    </GlassCard>
  );
}

const styles = StyleSheet.create({
  heroScore: { fontSize: 52 },
  cardHeader: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3 },
  icon: { width: 32, height: 32, borderRadius: 9, alignItems: "center", justifyContent: "center" },
  evidenceRow: { flexDirection: "row", alignItems: "flex-start", marginTop: DSSpace.s2 },
  footnote: { fontSize: 11, lineHeight: 16, paddingHorizontal: DSSpace.s1 },
});
