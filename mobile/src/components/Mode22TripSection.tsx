import React, { useEffect, useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import * as Sharing from "expo-sharing";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { glassSurface } from "@/components/ui";
import { MetricChart } from "@/components/MetricChart";
import { mode22Samples, type Mode22Summary } from "@/core/storage/mode22Repository";
import { MODE22_GROUPS, mode22Defs, type Mode22Def } from "@/core/obd/mode22";
import { exportMode22CSV } from "@/core/export/csvExporter";

const DEFS = mode22Defs("bmwFSeries");
const defOf = (did: number) => DEFS.find((d) => d.did === did);

/** A trip's Mode 22 samples: min / avg / max per DID, grouped like the raw screen. Renders nothing without samples. */
export function Mode22TripSection({ tripId }: { tripId: string }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [summary, setSummary] = useState<Mode22Summary[]>([]);

  useEffect(() => {
    mode22Samples.summaryByTrip(tripId).then(setSummary).catch(() => undefined);
  }, [tripId]);

  if (summary.length === 0) return null;

  const exportCsv = async () => {
    const rows = await mode22Samples.allByTrip(tripId);
    const uri = await exportMode22CSV(tripId, rows, (did) => {
      const d = defOf(did);
      return { name: d ? t(d.nameKey) : "", unit: d?.unit ?? "" };
    });
    if (uri && (await Sharing.isAvailableAsync())) await Sharing.shareAsync(uri);
  };

  return (
    <View style={{ marginTop: DSSpace.s5 }}>
      <Text style={[styles.title, { color: colors.contentSecondary }]}>{t("trip.mode22.title")}</Text>
      <View style={[styles.card, { ...glassSurface(colors) }]}>
        {MODE22_GROUPS.map((g) => {
          const rows = summary.filter((s) => defOf(s.did)?.group === g);
          if (rows.length === 0) return null;
          return (
            <View key={g}>
              <Text style={[styles.group, { color: colors.contentTertiary }]}>{t(`mode22Raw.group.${g}`)}</Text>
              {rows.map((s) => (
                <DidRow key={s.did} tripId={tripId} summary={s} def={defOf(s.did)!} />
              ))}
            </View>
          );
        })}
        <Pressable onPress={exportCsv} style={styles.export}>
          <MaterialCommunityIcons name="file-delimited-outline" size={18} color={colors.accent} />
          <Text style={{ color: colors.accent, fontWeight: "600" }}>{t("trip.mode22.export")}</Text>
        </Pressable>
      </View>
    </View>
  );
}

function DidRow({ tripId, summary, def }: { tripId: string; summary: Mode22Summary; def: Mode22Def }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [series, setSeries] = useState<Array<{ t: number; value: number }> | undefined>();
  const show = (v: number) => `${Formatters.number(v, Math.abs(v) < 10 ? 2 : 1)} ${def.unit}`;

  // The series is only loaded when the row is opened.
  const toggle = async () => {
    if (series) return setSeries(undefined);
    const rows = await mode22Samples.seriesByTrip(tripId, def.did);
    setSeries(rows.map((r) => ({ t: r.ts, value: r.value })));
  };

  return (
    <View style={styles.row}>
      <Pressable onPress={toggle} style={{ flexDirection: "row", alignItems: "center" }}>
        <View style={{ flex: 1, minWidth: 0 }}>
          <Text style={{ color: colors.contentPrimary, fontSize: 14, fontWeight: "600" }}>{t(def.nameKey)}</Text>
          <Text style={{ color: colors.contentTertiary, fontSize: 12 }}>
            {t("trip.mode22.range", { n: summary.count, min: show(summary.min), avg: show(summary.avg), max: show(summary.max) })}
          </Text>
        </View>
        <MaterialCommunityIcons name={series ? "chevron-up" : "chart-line-variant"} size={18} color={colors.contentTertiary} />
      </Pressable>
      {series && (
        <View style={{ marginTop: DSSpace.s3 }}>
          <MetricChart samples={series} color={colors.accent} height={160} formatValue={show} emptyText={t("trip.sensors.tooShort")} />
        </View>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  title: { fontSize: 13, fontWeight: "600", textTransform: "uppercase", paddingHorizontal: DSSpace.screenEdge, marginBottom: DSSpace.s2 },
  card: { marginHorizontal: DSSpace.screenEdge, padding: DSSpace.s3, borderRadius: 16 },
  group: { fontSize: 12, fontWeight: "700", marginTop: DSSpace.s3 },
  row: { paddingVertical: DSSpace.s2 },
  export: { flexDirection: "row", alignItems: "center", gap: 8, paddingTop: DSSpace.s4 },
});
