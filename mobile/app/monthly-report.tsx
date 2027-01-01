import React, { useEffect, useState } from "react";
import { Screen, StatTile, PrimaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import * as Sharing from "expo-sharing";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { tripRepository } from "@/core/storage/tripRepository";
import { useEffectivePricePerLiter } from "@/core/fuel/effectivePrice";
import { emptyDrivingSummary, type DrivingSummary, type Trip } from "@/core/storage/models";
import { buildMonthlyReportPDF } from "@/core/export/pdfReportBuilder";

export default function MonthlyReportScreen() {
  const { t } = useTranslation();
  const settings = useAppSettings();
  const pricePerLiter = useEffectivePricePerLiter();
  const [summary, setSummary] = useState<DrivingSummary>(emptyDrivingSummary());
  const [trips, setTrips] = useState<Trip[]>([]);
  const [generating, setGenerating] = useState(false);

  useEffect(() => {
    const now = Date.now();
    const start = new Date(now);
    start.setMonth(start.getMonth() - 1);
    tripRepository.trips({ start: start.getTime(), end: now }).then((list) => {
      setTrips(list);
      tripRepository.summary({ start: start.getTime(), end: now }, pricePerLiter).then(setSummary);
    });
  }, [pricePerLiter]);

  const share = async () => {
    setGenerating(true);
    try {
      const uri = await buildMonthlyReportPDF(trips, pricePerLiter, settings.vehicleName);
      if (uri && (await Sharing.isAvailableAsync())) {
        await Sharing.shareAsync(uri);
      }
    } finally {
      setGenerating(false);
    }
  };

  return (
    <Screen back title={t("insights.monthlyReport")}>
      <StatTile label={t("trip.distance")} value={Formatters.distance(summary.distanceKm, settings)} icon="map-marker-distance" />
      <StatTile label={t("unit.liter")} value={Formatters.liters(summary.fuelUsedL)} icon="gas-station" />
      <StatTile label={t("fuel.cost")} value={Formatters.currency(summary.estimatedCost, settings.currencyCode)} icon="cash" />
      <PrimaryButton icon="share-variant" label={t("insights.generateReport")} loading={generating} onPress={share} />
    </Screen>
  );
}
