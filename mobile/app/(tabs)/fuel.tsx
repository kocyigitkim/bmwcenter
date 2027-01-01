import React, { useCallback, useEffect, useState } from "react";
import { View, Text, StyleSheet } from "react-native";
import { Screen, GlassCard, ChipGroup, Section, SectionHeader, ListRow, Button, EmptyState } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useFocusEffect } from "expo-router";
import { useTheme } from "@/design/theme";
import { DSSpace, DSFont, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { useOBDStore } from "@/core/obd/obdService";
import { tripRepository, type DateInterval } from "@/core/storage/tripRepository";
import { fuelRepository } from "@/core/storage/fuelRepository";
import { fuelCalibrator } from "@/core/fuel/fuelCalibrator";
import { fuelStatistics } from "@/core/fuel/fuelStatistics";
import { estimatedRangeKm } from "@/core/fuel/fuelCalculator";
import { useEffectivePricePerLiter } from "@/core/fuel/effectivePrice";
import { useRemoteFuelPrices } from "@/core/fuel/remoteFuelPriceStore";
import { emptyDrivingSummary, type DrivingSummary, type RefuelEntry } from "@/core/storage/models";
import { AddRefuelSheet } from "@/components/AddRefuelSheet";

type Period = "today" | "week" | "month" | "all";
const PERIODS: Period[] = ["today", "week", "month", "all"];

function rangeFor(period: Period): DateInterval {
  const now = Date.now();
  switch (period) {
    case "today": {
      const start = new Date();
      start.setHours(0, 0, 0, 0);
      return { start: start.getTime(), end: start.getTime() + 86400_000 };
    }
    case "week":
      return { start: now - 7 * 86400_000, end: now };
    case "month": {
      const start = new Date(now);
      start.setMonth(start.getMonth() - 1);
      return { start: start.getTime(), end: now };
    }
    case "all":
      return { start: 0, end: now };
  }
}

export default function FuelScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const snapshot = useOBDStore((s) => s.snapshot);
  const pricePerLiter = useEffectivePricePerLiter();
  const livePrice = useRemoteFuelPrices((s) => s[settings.fuelType]);
  const priceUpdatedAt = useRemoteFuelPrices((s) => s.lastFetchedAt);

  const [period, setPeriod] = useState<Period>("today");
  const [summary, setSummary] = useState<DrivingSummary>(emptyDrivingSummary());
  const [daily, setDaily] = useState<Array<{ date: number; liters: number }>>([]);
  const [refuels, setRefuels] = useState<RefuelEntry[]>([]);
  const [showAdd, setShowAdd] = useState(false);

  const reload = useCallback(async () => {
    const range = rangeFor(period);
    const [s, d, r] = await Promise.all([
      tripRepository.summary(range, pricePerLiter),
      fuelStatistics.dailyFuel(),
      fuelRepository.allRefuels(),
    ]);
    setSummary(s);
    setDaily(d);
    setRefuels(r);
  }, [period, pricePerLiter]);

  useFocusEffect(
    useCallback(() => {
      reload();
    }, [reload])
  );

  useEffect(() => {
    reload();
  }, [reload]);

  const rangeKm = estimatedRangeKm(
    snapshot.fuelLevelPct,
    settings.tankCapacityL,
    summary.avgL100 > 0 ? summary.avgL100 : undefined
  );
  const maxLiters = Math.max(...daily.map((d) => d.liters), 0.1);

  return (
    <Screen tab title={t("tab.fuel")}>
      <ChipGroup<Period> value={period} onChange={setPeriod} options={PERIODS.map((p) => ({ value: p, label: t(`fuel.${p}`) }))} />

      <GlassCard decoration="wave">
        <View style={styles.bigRow}>
          <Text style={[styles.bigValue, ITALIC_NUM, { color: colors.contentPrimary }]}>{Formatters.number(summary.fuelUsedL, 2)}</Text>
          <Text style={{ color: colors.contentSecondary, fontSize: DSFont.cardUnit }}>{t("unit.liter")}</Text>
        </View>
        <View style={styles.microRow}>
          <Micro label={t("trip.distance")} value={Formatters.distance(summary.distanceKm, settings)} />
          <Micro
            label={t("trip.average")}
            value={Formatters.consumption(summary.avgL100 === 0 ? undefined : summary.avgL100, settings)}
          />
          <Micro label={t("fuel.cost")} value={Formatters.currency(summary.estimatedCost, settings.currencyCode)} />
        </View>
        <View style={styles.priceSourceRow}>
          <MaterialCommunityIcons
            name={livePrice != null ? "cloud-check-outline" : "pencil-outline"}
            size={13}
            color={colors.contentTertiary}
          />
          <Text style={{ color: colors.contentTertiary, fontSize: 11, marginLeft: 4 }}>
            {livePrice != null
              ? t("fuel.priceSource.live", {
                  price: Formatters.currency(livePrice, settings.currencyCode),
                  time: priceUpdatedAt ? new Date(priceUpdatedAt).toLocaleDateString() : "",
                })
              : t("fuel.priceSource.manual", { price: Formatters.currency(pricePerLiter, settings.currencyCode) })}
          </Text>
        </View>
      </GlassCard>

      <GlassCard style={{ height: 140 }}>
        <View style={styles.chartRow}>
          {daily.map((d) => (
            <View key={d.date} style={styles.chartBarWrap}>
              <View
                style={[
                  styles.chartBar,
                  { height: Math.max(4, (d.liters / maxLiters) * 100), backgroundColor: colors.accent, shadowColor: colors.accent },
                ]}
              />
            </View>
          ))}
        </View>
      </GlassCard>

      <GlassCard glow>
        <View style={styles.rangeRow}>
          <MaterialCommunityIcons name="gas-station" size={28} color={colors.accent} />
          <View style={{ flex: 1 }}>
            <Text style={{ color: colors.contentSecondary, fontSize: 13 }}>{t("fuel.estimatedRange")}</Text>
            <Text style={[styles.rangeValue, ITALIC_NUM, { color: colors.contentPrimary }]}>{Formatters.distance(rangeKm, settings)}</Text>
            <Text style={{ color: colors.contentSecondary, fontSize: 13 }}>{Formatters.percent(snapshot.fuelLevelPct)}</Text>
          </View>
        </View>
      </GlassCard>

      <View>
        <SectionHeader title={t("fuel.lastRefuel")} right={<Button size="sm" variant="secondary" icon="plus" label={t("fuel.addRefuel")} onPress={() => setShowAdd(true)} />} />
        {refuels.length === 0 ? (
          <EmptyState icon="gas-station-outline" title={t("fuel.empty.title")} />
        ) : (
          <Section>
            {refuels.slice(0, 10).map((entry) => (
              <ListRow
                key={entry.id}
                title={new Date(entry.date).toLocaleDateString()}
                subtitle={entry.stationName || undefined}
                value={Formatters.liters(entry.liters)}
                trailing={entry.isFullTank ? <StatusPill2 label={t("fuel.fullTank")} /> : undefined}
              />
            ))}
          </Section>
        )}
      </View>

      <AddRefuelSheet
        visible={showAdd}
        onClose={() => setShowAdd(false)}
        onSubmit={async (entry) => {
          await fuelRepository.addRefuel(entry, settings.currencyCode);
          // A full-tank refuel may complete a calibration pair — evaluate it at
          // the moment it happens, not only if the user opens the calibration screen.
          if (entry.isFullTank) {
            fuelCalibrator.evaluateLatestFullTankPair().catch(() => undefined);
          }
          setShowAdd(false);
          reload();
        }}
      />
    </Screen>
  );
}

function StatusPill2({ label }: { label: string }) {
  const { colors } = useTheme();
  return (
    <View style={[styles.badge, { backgroundColor: withAlpha(colors.accent, 0.16), borderColor: colors.accent }]}>
      <Text style={{ color: colors.accent, fontSize: 11, fontWeight: "600" }}>{label}</Text>
    </View>
  );
}

function Micro({ label, value }: { label: string; value: string }) {
  const { colors } = useTheme();
  return (
    <View style={{ flex: 1 }}>
      <Text style={[ITALIC_NUM, { color: colors.contentPrimary, fontSize: 16 }]} numberOfLines={1} adjustsFontSizeToFit>{value}</Text>
      <Text style={{ color: colors.contentTertiary, fontSize: 11 }}>{label}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  bigRow: { flexDirection: "row", alignItems: "baseline", gap: DSSpace.s2, marginBottom: DSSpace.s3 },
  bigValue: { fontSize: DSFont.metricXL },
  priceSourceRow: { flexDirection: "row", alignItems: "center", marginTop: DSSpace.s2 },
  microRow: { flexDirection: "row", gap: DSSpace.s4 },
  chartRow: { flex: 1, flexDirection: "row", alignItems: "flex-end", gap: 4 },
  chartBarWrap: { flex: 1, alignItems: "center", justifyContent: "flex-end" },
  chartBar: { width: "70%", borderRadius: 3, minHeight: 4, shadowOpacity: 0.5, shadowRadius: 6, shadowOffset: { width: 0, height: 0 } },
  rangeRow: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3 },
  rangeValue: { fontSize: DSFont.metricL },
  badge: { paddingHorizontal: 8, paddingVertical: 2, borderRadius: 999, borderWidth: 1 },
});
