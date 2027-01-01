import React, { useCallback, useState } from "react";
import { View, Text, StyleSheet } from "react-native";
import { Screen, Panel, Section, ListRow, GlassCard, PrimaryButton, DangerButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useRouter } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { useOBDStore } from "@/core/obd/obdService";
import { ELM327Commands } from "@/core/obd/elm327Commands";
import { readinessVerdict, type ReadinessStatus } from "@/core/obd/readiness";
import { activeVehicleId } from "@/core/vehicle/useGarage";
import { rememberReadiness } from "@/core/health/healthRepository";
import { db } from "@/core/storage/db";
import { dtcRecords } from "@/core/storage/schema";
import { ownedByActiveVehicle } from "@/core/vehicle/vehicleScope";
import { useAlertEngine } from "@/core/alerts/alertEngine";
import type { DTC } from "@/core/obd/vehicleSnapshot";

export default function ScanScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const router = useRouter();
  const transport = useOBDStore((s) => s.transport);
  const connection = useOBDStore((s) => s.connection);
  const snapshot = useOBDStore((s) => s.snapshot);
  const [dtcs, setDtcs] = useState<DTC[] | null>(null);
  const [readiness, setReadiness] = useState<ReadinessStatus | undefined>();
  const [scanning, setScanning] = useState(false);
  /** True when the stored-code read failed: the screen must not claim either "no issues" or faults. */
  const [readFailed, setReadFailed] = useState(false);
  const readDTCs = useOBDStore((s) => s.readDTCs);
  const readReadiness = useOBDStore((s) => s.readReadiness);
  const readFreezeFrame = useOBDStore((s) => s.readFreezeFrame);

  const runScan = useCallback(async () => {
    setScanning(true);
    setReadFailed(false);
    try {
      const stored = await readDTCs("stored");
      if (!stored.ok) {
        setDtcs(null);
        setReadFailed(true);
        return;
      }
      const pending = await readDTCs("pending");
      // Permanent codes cannot be cleared with Mode 04 and are what an inspection
      // actually blocks on, so they must be read and labelled separately.
      const permanent = await readDTCs("permanent");
      const codes = [
        ...stored.codes,
        ...(pending.ok ? pending.codes : []),
        ...(permanent.ok ? permanent.codes : []),
      ];
      // A code present in several services keeps the most serious label.
      const rank: Record<string, number> = { pending: 0, stored: 1, permanent: 2 };
      const dedup = new Map<string, DTC>();
      for (const c of codes) {
        const prev = dedup.get(c.code);
        if (!prev || rank[c.status]! > rank[prev.status]!) dedup.set(c.code, c);
      }
      const found = [...dedup.values()];
      setDtcs(found);

      const r = await readReadiness();
      setReadiness(r);
      if (r) rememberReadiness(r);
      const frame = found.some((c) => c.status !== "pending") ? await readFreezeFrame() : undefined;

      const existing = await db.select().from(dtcRecords).where(ownedByActiveVehicle(dtcRecords.vehicleId));
      const existingCodes = new Set(existing.map((r) => r.code));
      const freshlyDiscovered = found.filter((c) => !existingCodes.has(c.code));
      if (freshlyDiscovered.length > 0) {
        await db.insert(dtcRecords).values(
          freshlyDiscovered.map((c) => ({
            vehicleId: activeVehicleId(),
            code: c.code,
            seenAt: Date.now(),
            status: c.status,
            freezeFrameJSON: frame ? JSON.stringify(frame) : null,
          }))
        );
        // A pending code is a watch item, not a confirmed fault, so it never raises the alert.
        useAlertEngine.getState().notifyNewDTCs(freshlyDiscovered.filter((c) => c.status !== "pending"));
      }
    } catch {
      setDtcs(null);
      setReadFailed(true);
    } finally {
      setScanning(false);
    }
  }, [readDTCs, readReadiness, readFreezeFrame]);

  const clearCodes = useCallback(async () => {
    await transport.writeAndRead(ELM327Commands.clearDTCs, 4000).catch(() => undefined);
    await db.delete(dtcRecords).where(ownedByActiveVehicle(dtcRecords.vehicleId));
    // Mode 04 does not erase permanent codes, and it resets every readiness
    // monitor — re-reading is the only honest way to show what is left.
    await runScan();
  }, [transport, runScan]);

  const verdict = readiness ? readinessVerdict(readiness) : undefined;
  const verdictColor = verdict === "ready" ? colors.semNominal : colors.semAttention;
  return (
    <Screen back title={t("scan.title")}>
      <PrimaryButton
        icon="magnify-scan"
        label={t("scan.startScan")}
        loading={scanning}
        disabled={connection.status !== "connected"}
        onPress={runScan}
      />

      {readiness && (
        <Panel
          icon={verdict === "ready" ? "leaf" : "leaf-off"}
          tint={verdictColor}
          title={t("readiness.title")}
          chip={{ label: t(`readiness.verdict.${verdict}`), color: verdictColor }}
        >
          <Text style={{ color: colors.contentSecondary, fontSize: 12, marginBottom: DSSpace.s2 }}>
            {readiness.milOn ? t("readiness.milOn", { count: readiness.dtcCount }) : t("readiness.milOff")}
          </Text>
          {readiness.monitors
            .filter((m) => m.supported)
            .map((m) => (
              <View key={m.key} style={styles.monitorRow}>
                <MaterialCommunityIcons
                  name={m.complete ? "check-circle" : "progress-clock"}
                  size={15}
                  color={m.complete ? colors.semNominal : colors.semAttention}
                />
                <Text style={{ color: colors.contentPrimary, fontSize: 13, marginLeft: DSSpace.s2, flex: 1 }}>
                  {t(`obd.monitor.${m.key}`)}
                </Text>
                <Text style={{ color: colors.contentTertiary, fontSize: 12 }}>
                  {t(m.complete ? "readiness.complete" : "readiness.incomplete")}
                </Text>
              </View>
            ))}
        </Panel>
      )}

      {readFailed && (
        <Section>
          <ListRow
            icon="alert-circle-outline"
            title={t("scan.readFailed")}
            subtitle={t("scan.readFailedHint")}
            value={t("scan.tryAgain")}
            onPress={runScan}
          />
        </Section>
      )}

      {dtcs != null && dtcs.length === 0 && (
        <GlassCard glow glowColor={colors.semNominal}>
          <View style={styles.okRow}>
            <MaterialCommunityIcons name="check-circle" size={22} color={colors.semNominal} />
            <Text style={{ color: colors.contentPrimary }}>{t("scan.noIssues")}</Text>
          </View>
        </GlassCard>
      )}

      {dtcs != null && dtcs.length > 0 && (
        <Section>
          {dtcs.map((code) => (
            <ListRow
              key={code.code}
              icon="alert-circle"
              title={code.code}
              subtitle={`${t(`dtc.status.${code.status}`)}${code.status === "pending" ? ` · ${t("scan.pendingNote")}` : ""}`}
              onPress={() => router.push(`/dtc/${code.code}?status=${code.status}`)}
            />
          ))}
        </Section>
      )}

      <Section>
        <ListRow icon="book-search" title={t("settings.dtcCatalog")} onPress={() => router.push("/dtc-catalog")} />
      </Section>

      {dtcs != null && dtcs.length > 0 && <DangerButton icon="delete-outline" label={t("scan.clearCodes")} onPress={clearCodes} />}
    </Screen>
  );
}

const styles = StyleSheet.create({
  okRow: { flexDirection: "row", alignItems: "center", gap: DSSpace.s2 },
  monitorRow: { flexDirection: "row", alignItems: "center", paddingVertical: 5 },
});
