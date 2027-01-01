import React, { useEffect, useState } from "react";
import { View, Text, StyleSheet } from "react-native";
import { Screen, GlassCard, Section, ListRow, EmptyState } from "@/components/ui";
import { useLocalSearchParams } from "expo-router";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { eq } from "drizzle-orm";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { db } from "@/core/storage/db";
import { dtcRecords } from "@/core/storage/schema";
import { ownedByActiveVehicle } from "@/core/vehicle/vehicleScope";
import type { FreezeFrameValues } from "@/core/obd/freezeFrame";

/**
 * The ECU's own snapshot from the moment the fault set (Mode 02), stored at scan
 * time. This used to render the *live* values captured while scanning, which is
 * a different thing entirely and made the screen misleading.
 */
export default function FreezeFrameScreen() {
  const { code } = useLocalSearchParams<{ code: string }>();
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const [frame, setFrame] = useState<FreezeFrameValues | undefined>();
  const [capturedAt, setCapturedAt] = useState<number | undefined>();
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!code) return;
    db.select()
      .from(dtcRecords)
      .where(ownedByActiveVehicle(dtcRecords.vehicleId, eq(dtcRecords.code, code)))
      .then((rows) => {
        const withFrame = rows.find((r) => r.freezeFrameJSON);
        if (withFrame?.freezeFrameJSON) {
          try {
            setFrame(JSON.parse(withFrame.freezeFrameJSON) as FreezeFrameValues);
            setCapturedAt(withFrame.seenAt);
          } catch {
            setFrame(undefined);
          }
        }
        setLoading(false);
      })
      .catch(() => setLoading(false));
  }, [code]);

  const rows: Array<{ label: string; value: string }> = frame
    ? [
        { label: t("metric.rpm"), value: Formatters.rpm(frame.rpm) },
        { label: t("metric.speed"), value: Formatters.speed(frame.speedKmh, settings) },
        { label: t("metric.coolant"), value: Formatters.temperature(frame.coolantC, settings) },
        { label: t("metric.engineLoad"), value: Formatters.percent(frame.engineLoadPct) },
        { label: t("metric.throttle"), value: Formatters.percent(frame.throttlePct) },
        { label: t("metric.intakeAir"), value: Formatters.temperature(frame.intakeAirC, settings) },
        { label: t("metric.map"), value: frame.mapKpa != null ? `${Formatters.number(frame.mapKpa, 0)} kPa` : "--" },
        { label: t("metric.maf"), value: frame.mafGs != null ? `${Formatters.number(frame.mafGs, 1)} g/s` : "--" },
        { label: t("metric.fuelTrimShort"), value: Formatters.percent(frame.fuelTrimShortPct) },
        { label: t("metric.fuelTrimLong"), value: Formatters.percent(frame.fuelTrimLongPct) },
      ].filter((r) => r.value !== "--")
    : [];

  return (
    <Screen back title={t("freezeFrame.title")} subtitle={`${code ?? ""} · ${t("freezeFrame.subtitle")}`}>
      {loading ? null : rows.length === 0 ? (
        <EmptyState icon="camera-off-outline" title={t("freezeFrame.empty")} />
      ) : (
        <>
          {frame?.triggerCode && frame.triggerCode !== code && (
            <GlassCard padding={DSSpace.s3}>
              <View style={styles.notice}>
                <MaterialCommunityIcons name="information-outline" size={16} color={colors.semAttention} />
                <Text style={{ color: colors.contentSecondary, fontSize: 12, flex: 1 }}>
                  {t("freezeFrame.otherTrigger", { code: frame.triggerCode })}
                </Text>
              </View>
            </GlassCard>
          )}
          <Section>
            {rows.map((r) => (
              <ListRow key={r.label} title={r.label} value={r.value} />
            ))}
          </Section>
          {capturedAt != null && (
            <Text style={[styles.footnote, { color: colors.contentTertiary }]}>
              {t("freezeFrame.capturedAt", { date: new Date(capturedAt).toLocaleString() })}
            </Text>
          )}
        </>
      )}
    </Screen>
  );
}

const styles = StyleSheet.create({
  notice: { flexDirection: "row", alignItems: "center", gap: DSSpace.s2 },
  footnote: { fontSize: 11, paddingHorizontal: DSSpace.s1 },
});
