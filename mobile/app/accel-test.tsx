import React, { useEffect, useRef, useState } from "react";
import { Text } from "react-native";
import { Screen, GlassCard, PrimaryButton, Section, ListRow, EmptyState } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, ITALIC_NUM } from "@/design/tokens";
import { useOBDStore } from "@/core/obd/obdService";
import { db } from "@/core/storage/db";
import { accelRecords } from "@/core/storage/schema";
import { maintenanceRepository } from "@/core/storage/maintenanceRepository";
import { useCareCoordinator } from "@/core/care/careCoordinator";
import type { accelRecords as AccelRecordsTable } from "@/core/storage/schema";
import { activeVehicleId } from "@/core/vehicle/useGarage";

export default function AccelTestScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const snapshot = useOBDStore((s) => s.snapshot);
  const connection = useOBDStore((s) => s.connection);
  const isEngineReady = useCareCoordinator((s) => s.isEngineReady);
  const readinessLabel = useCareCoordinator((s) => s.readinessLabel);
  const [armed, setArmed] = useState(false);
  const [elapsed, setElapsed] = useState<number | null>(null);
  const [runs, setRuns] = useState<(typeof AccelRecordsTable.$inferSelect)[]>([]);
  const startedAt = useRef<number | null>(null);

  useEffect(() => {
    maintenanceRepository.accelHistory().then(setRuns);
  }, []);

  useEffect(() => {
    if (!armed) return;
    const speed = snapshot.speedKmh ?? 0;
    if (startedAt.current == null && speed <= 1) {
      startedAt.current = Date.now();
    } else if (startedAt.current != null && speed >= 100) {
      const t0to100 = (Date.now() - startedAt.current) / 1000;
      setElapsed(t0to100);
      setArmed(false);
      db.insert(accelRecords)
        .values({ vehicleId: activeVehicleId() ?? null, date: Date.now(), t0to100, sampleRateHz: 4 })
        .then(() => maintenanceRepository.accelHistory().then(setRuns));
      startedAt.current = null;
    }
  }, [snapshot.speedKmh, armed]);

  const ready = connection.status === "connected" && !armed && isEngineReady;
  return (
    <Screen back title={t("accel.title")}>
      {elapsed != null && (
        <GlassCard glow style={{ alignItems: "center" }}>
          <Text style={[ITALIC_NUM, { color: colors.accent, fontSize: DSFont.display }]}>{elapsed.toFixed(2)}s</Text>
        </GlassCard>
      )}
      <PrimaryButton
        label={armed ? "…" : t("accel.start")}
        icon="timer-outline"
        disabled={!ready}
        onPress={() => {
          setElapsed(null);
          startedAt.current = null;
          setArmed(true);
        }}
      />
      {!isEngineReady && connection.status === "connected" && (
        <Text style={{ color: colors.contentTertiary, textAlign: "center", fontSize: 12 }}>
          {t("accel.notReady", { defaultValue: readinessLabel ?? "Warming up…" })}
        </Text>
      )}
      {runs.length === 0 ? (
        <EmptyState icon="timer-outline" title={t("accel.empty")} />
      ) : (
        <Section>
          {runs.map((r) => (
            <ListRow key={r.id} title={new Date(r.date).toLocaleDateString()} value={`${r.t0to100?.toFixed(2)}s`} />
          ))}
        </Section>
      )}
    </Screen>
  );
}
