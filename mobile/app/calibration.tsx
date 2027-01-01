import React, { useState } from "react";
import { View, Text, StyleSheet, TextInput } from "react-native";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, DSRadius, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { useAppSettings } from "@/core/settings/appSettings";
import { fuelCalibrator } from "@/core/fuel/fuelCalibrator";
import { speedCalibrator } from "@/core/analysis/speedCalibrator";
import { useCalibrationStatus } from "@/core/calibration/useCalibrationStatus";
import { useOBDStore } from "@/core/obd/obdService";
import { IconButton, Screen, Panel, ProgressBar, SwitchRow, SecondaryButton, DangerButton } from "@/components/ui";
import { CLUSTER_OFFSET_RANGE, CLUSTER_PCT_RANGE, clusterPctFromReadings } from "@/core/analysis/clusterSpeed";

type IconName = keyof typeof MaterialCommunityIcons.glyphMap;

export default function CalibrationScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const { fuel, speed, reload } = useCalibrationStatus();

  const fuelDone = fuel?.isCalibrated ?? false;
  const speedDone = speed.isCalibrated;

  const imperial = settings.unitSystem === "imperial";
  const toKmh = (v: number) => (imperial ? v / 0.621371 : v);
  const liveKmh = useOBDStore((s) => s.snapshot.speedKmh);
  const [clusterText, setClusterText] = useState("");
  const [appText, setAppText] = useState("");
  const setPct = (v: number) =>
    settings.set("clusterSpeedPct", Math.min(Math.max(Math.round(v * 10) / 10, CLUSTER_PCT_RANGE[0]), CLUSTER_PCT_RANGE[1]));
  const setOffset = (v: number) =>
    settings.set("clusterSpeedOffsetKmh", Math.min(Math.max(Math.round(v), CLUSTER_OFFSET_RANGE[0]), CLUSTER_OFFSET_RANGE[1]));
  const applyReadings = () => {
    // The app value is the unadjusted OBD speed, so prefer the live one when the field is empty.
    const appValue = appText.trim() ? parseFloat(appText.replace(",", ".")) : liveKmh != null ? liveKmh * (imperial ? 0.621371 : 1) : NaN;
    const pct = clusterPctFromReadings(toKmh(parseFloat(clusterText.replace(",", "."))), toKmh(appValue), settings.clusterSpeedOffsetKmh);
    if (pct != null) setPct(pct);
  };
  const adjustLabel =
    settings.clusterSpeedPct === 0 && settings.clusterSpeedOffsetKmh === 0
      ? t("calibration.cluster.off")
      : `+${settings.clusterSpeedPct.toFixed(1)}% +${settings.clusterSpeedOffsetKmh} km/h`;

  return (
    <Screen back title={t("calibration.title")}>
      <Text style={[styles.intro, { color: colors.contentSecondary }]}>{t("calibration.intro")}</Text>

      {/* ---- Fuel ---- */}
      <Panel
        icon="gas-station"
        tint={colors.accent}
        title={t("calibration.fuel.title")}
        chip={
          fuelDone
            ? { label: t("calibration.done"), color: colors.semNominal }
            : { label: t("calibration.progressChip", { count: fuel?.acceptedCount ?? 0, total: fuel?.requiredCount ?? 2 }), color: colors.semAttention }
        }
      >
        <Text style={[styles.body, { color: colors.contentSecondary }]}>{t("calibration.fuel.how")}</Text>
        <Step index={1} text={t("calibration.fuel.step1")} />
        <Step index={2} text={t("calibration.fuel.step2")} />
        <Step index={3} text={t("calibration.fuel.step3")} />

        {fuel?.lastSample && !fuel.lastSample.accepted && fuel.lastSample.rejection && (
          <View style={[styles.notice, { backgroundColor: withAlpha(colors.semAttention, 0.12) }]}>
            <MaterialCommunityIcons name="information-outline" size={15} color={colors.semAttention} />
            <Text style={{ color: colors.contentPrimary, fontSize: 13, flex: 1 }}>
              {t(`calibration.fuel.rejected.${fuel.lastSample.rejection}`, {
                km: Math.round(fuel.lastSample.distanceKm),
                liters: fuel.lastSample.calculatedL.toFixed(1),
              })}
            </Text>
          </View>
        )}

        <ValueRow label={t("calibration.factor")} value={settings.fuelCalibrationFactor.toFixed(3)} />
        <ResetButton onPress={() => fuelCalibrator.reset().then(reload)} />
      </Panel>

      {/* ---- Speed ---- */}
      <Panel
        icon="speedometer"
        tint={colors.semInfo}
        title={t("calibration.speed.title")}
        chip={
          speedDone
            ? { label: t("calibration.done"), color: colors.semNominal }
            : { label: t("calibration.progressChip", { count: speed.sampleCount, total: speed.requiredSamples }), color: colors.semAttention }
        }
      >
        <Text style={[styles.body, { color: colors.contentSecondary }]}>{t("calibration.speed.scope")}</Text>
        <Text style={[styles.body, { color: colors.contentSecondary }]}>{t("calibration.speed.how")}</Text>

        <View style={styles.progressWrap}>
          <ProgressBar frac={speed.progress} semantic="nominal" width="100%" fill={speedDone ? colors.semNominal : colors.accent} />
          <Text style={{ color: colors.contentTertiary, fontSize: 11, marginTop: 4 }}>
            {t("calibration.speed.samples", { count: speed.sampleCount, total: speed.requiredSamples })}
          </Text>
        </View>

        <ValueRow label={t("calibration.factor")} value={settings.speedCalibrationFactor.toFixed(3)} />
        <SwitchRow label={t("calibration.applySpeed")} value={settings.applySpeedCorrection} onValueChange={(v) => settings.set("applySpeedCorrection", v)} />
        <ResetButton
          onPress={() => {
            speedCalibrator.reset();
            reload();
          }}
        />
      </Panel>

      {/* ---- Instrument cluster ---- */}
      <Panel icon="gauge" tint={colors.semAttention} title={t("calibration.cluster.title")} chip={{ label: adjustLabel, color: colors.semAttention }}>
        <Text style={[styles.body, { color: colors.contentSecondary }]}>{t("calibration.cluster.why")}</Text>
        <View style={styles.inputRow}>
          <View style={{ flex: 1 }}>
            <Text style={{ color: colors.contentTertiary, fontSize: 11 }}>{t("calibration.cluster.clusterShows")}</Text>
            <TextInput
              value={clusterText}
              onChangeText={setClusterText}
              keyboardType="decimal-pad"
              placeholder="60"
              placeholderTextColor={colors.contentTertiary}
              style={[styles.input, { color: colors.contentPrimary, backgroundColor: colors.surface2, borderColor: colors.glassEdge }]}
            />
          </View>
          <View style={{ flex: 1 }}>
            <Text style={{ color: colors.contentTertiary, fontSize: 11 }}>{t("calibration.cluster.appShows")}</Text>
            <TextInput
              value={appText}
              onChangeText={setAppText}
              keyboardType="decimal-pad"
              placeholder={liveKmh != null ? String(Math.round(liveKmh * (imperial ? 0.621371 : 1))) : "55"}
              placeholderTextColor={colors.contentTertiary}
              style={[styles.input, { color: colors.contentPrimary, backgroundColor: colors.surface2, borderColor: colors.glassEdge }]}
            />
          </View>
        </View>
        <SecondaryButton label={t("calibration.cluster.apply")} icon="check" onPress={applyReadings} size="sm" inline />
        <Stepper
          label={t("calibration.cluster.percent")}
          value={`${settings.clusterSpeedPct.toFixed(1)} %`}
          onMinus={() => setPct(settings.clusterSpeedPct - 0.5)}
          onPlus={() => setPct(settings.clusterSpeedPct + 0.5)}
        />
        <Stepper
          label={t("calibration.cluster.offset")}
          value={`${settings.clusterSpeedOffsetKmh} km/h`}
          onMinus={() => setOffset(settings.clusterSpeedOffsetKmh - 1)}
          onPlus={() => setOffset(settings.clusterSpeedOffsetKmh + 1)}
        />
        <Text style={[styles.body, { color: colors.contentTertiary, marginTop: DSSpace.s2 }]}>{t("calibration.cluster.scope")}</Text>
        <ResetButton
          onPress={() => {
            settings.set("clusterSpeedPct", 0);
            settings.set("clusterSpeedOffsetKmh", 0);
          }}
        />
      </Panel>
    </Screen>
  );
}

function Stepper({ label, value, onMinus, onPlus }: { label: string; value: string; onMinus: () => void; onPlus: () => void }) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  return (
    <View style={styles.switchRow}>
      <Text style={{ color: colors.contentPrimary, flex: 1, fontSize: 15 }}>{label}</Text>
      <IconButton icon="minus" onPress={onMinus} accessibilityLabel={t("calibration.cluster.decrease")} size={34} />
      <Text style={[ITALIC_NUM, { color: colors.contentPrimary, minWidth: 76, textAlign: "center" }]}>{value}</Text>
      <IconButton icon="plus" onPress={onPlus} accessibilityLabel={t("calibration.cluster.increase")} size={34} />
    </View>
  );
}

function Step({ index, text }: { index: number; text: string }) {
  const { colors } = useTheme();
  return (
    <View style={styles.stepRow}>
      <View style={[styles.stepBadge, { backgroundColor: withAlpha(colors.accent, 0.14) }]}>
        <Text style={{ color: colors.accent, fontSize: 11, fontWeight: "700" }}>{index}</Text>
      </View>
      <Text style={{ color: colors.contentPrimary, fontSize: 14, flex: 1, lineHeight: 19 }}>{text}</Text>
    </View>
  );
}

function ValueRow({ label, value }: { label: string; value: string }) {
  const { colors } = useTheme();
  return (
    <View style={[styles.valueRow, { borderTopColor: colors.hairline }]}>
      <Text style={{ color: colors.contentPrimary, flex: 1, fontSize: 15 }}>{label}</Text>
      <Text style={[ITALIC_NUM, { color: colors.contentSecondary, fontSize: 16 }]}>{value}</Text>
    </View>
  );
}

function ResetButton({ onPress }: { onPress: () => void }) {
  const { t } = useTranslation();
  return <DangerButton size="sm" label={t("calibration.reset")} onPress={onPress} style={{ marginTop: DSSpace.s2 }} />;
}

const styles = StyleSheet.create({
  header: { flexDirection: "row", alignItems: "center", gap: DSSpace.s2, paddingHorizontal: DSSpace.screenEdge, marginBottom: DSSpace.s2 },
  title: { fontSize: 22, fontWeight: "700" },
  intro: { fontSize: 13, lineHeight: 18, paddingHorizontal: DSSpace.screenEdge, marginBottom: DSSpace.s4 },
  sectionCard: { marginHorizontal: DSSpace.screenEdge, borderRadius: DSRadius.card, padding: DSSpace.cardPadding },
  sectionHeader: { flexDirection: "row", alignItems: "center", gap: DSSpace.s2, marginBottom: DSSpace.s3 },
  sectionIcon: { width: 32, height: 32, borderRadius: 9, alignItems: "center", justifyContent: "center" },
  sectionTitle: { fontSize: 16, fontWeight: "700", flex: 1 },
  chip: { paddingHorizontal: 9, paddingVertical: 4, borderRadius: 999 },
  body: { fontSize: 13, lineHeight: 18, marginBottom: DSSpace.s3 },
  stepRow: { flexDirection: "row", alignItems: "flex-start", gap: DSSpace.s2, marginBottom: DSSpace.s2 },
  stepBadge: { width: 20, height: 20, borderRadius: 10, alignItems: "center", justifyContent: "center", marginTop: 1 },
  notice: { flexDirection: "row", alignItems: "flex-start", gap: 6, borderRadius: 12, padding: DSSpace.s3, marginTop: DSSpace.s2, marginBottom: DSSpace.s2 },
  progressWrap: { marginTop: DSSpace.s2, marginBottom: DSSpace.s2 },
  progressTrack: { height: 8, borderRadius: 4, overflow: "hidden" },
  progressFill: { height: 8, borderRadius: 4 },
  valueRow: { flexDirection: "row", alignItems: "center", paddingVertical: DSSpace.s3, borderTopWidth: StyleSheet.hairlineWidth, marginTop: DSSpace.s2 },
  inputRow: { flexDirection: "row", gap: DSSpace.s3, marginBottom: DSSpace.s3 },
  input: { borderWidth: 1, borderRadius: DSRadius.segmentTile, paddingHorizontal: 12, paddingVertical: 8, fontSize: 16, marginTop: 4 },
  switchRow: { flexDirection: "row", alignItems: "center", paddingVertical: DSSpace.s2 },
  resetButton: { alignItems: "center", paddingVertical: DSSpace.s2, marginTop: DSSpace.s1 },
});
