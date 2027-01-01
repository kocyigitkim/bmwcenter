import React, { useEffect, useState } from "react";
import { Screen, Section, ListRow, EmptyState } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { Formatters } from "@/design/formatters";
import { maintenanceRepository } from "@/core/storage/maintenanceRepository";
import type { crankRecords } from "@/core/storage/schema";

export default function BatteryHealthScreen() {
  const { t } = useTranslation();
  const [records, setRecords] = useState<(typeof crankRecords.$inferSelect)[]>([]);

  useEffect(() => {
    maintenanceRepository.crankHistory().then(setRecords);
  }, []);

  return (
    <Screen back title={t("battery.title")}>
      {records.length === 0 ? (
        <EmptyState icon="car-battery" title={t("battery.empty")} />
      ) : (
        <Section>
          {records.map((r) => (
            <ListRow
              key={r.id}
              icon="car-battery"
              title={new Date(r.date).toLocaleDateString()}
              subtitle={`min ${Formatters.voltage(r.minVoltage)} · resting ${Formatters.voltage(r.restingVoltage)}`}
            />
          ))}
        </Section>
      )}
    </Screen>
  );
}
