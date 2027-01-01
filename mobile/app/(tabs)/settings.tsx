import React, { useState } from "react";
import { Screen, Section, ListRow, SwitchRow, ChipGroup as SegmentRow, Hint, Divided, InputRow, DangerButton, PrimaryButton, SecondaryButton, EmptyState } from "@/components/ui";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import * as CM from "@/core/dashboard/clusterMath";
import { ActivityIndicator, Alert } from "react-native";
import { useTranslation } from "react-i18next";
import { useRouter } from "expo-router";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import {
  useAppSettings,
  type ConsumptionUnit,
  type FuelType,
  type PressureUnit,
  type TemperatureUnit,
  type UnitSystem,
} from "@/core/settings/appSettings";
import * as Sharing from "expo-sharing";
import { tripRepository } from "@/core/storage/tripRepository";
import { exportTripsCSV } from "@/core/export/csvExporter";
import { useRemoteFuelPrices } from "@/core/fuel/remoteFuelPriceStore";
import { fetchAndApplyFuelPrices } from "@/core/fuel/fuelPriceService";
import { Formatters } from "@/design/formatters";
import { tripNotification } from "@/core/notifications/tripNotification";
import { applyBackup, exportBackup, pickBackup, type RestoreOutcome } from "@/core/backup/backupService";
import { describeBackup } from "@/core/backup/backupFormat";
import { setSimulatedAdapter, legacySimulatedDataRemovable, removeLegacySimulatedData } from "@/core/session/simulation";
import { disableAppAlertsImmediately, stopSpokenAlertOutput } from "@/core/alerts/alertControls";

export default function SettingsScreen() {
  const { t, i18n } = useTranslation();
  const { colors } = useTheme();
  const router = useRouter();
  const settings = useAppSettings();

  return (
    <Screen tab title={t("settings.title")}>

      <Section title={t("settings.connection")}>
        <SwitchRow label={t("settings.autoConnect")} value={settings.autoConnectOnLaunch} onValueChange={(v) => settings.set("autoConnectOnLaunch", v)} />
        <SwitchRow label={t("settings.autoReconnect")} value={settings.autoReconnect} onValueChange={(v) => settings.set("autoReconnect", v)} />
        <SwitchRow
          label={t("settings.liveTripNotification")}
          value={settings.liveTripNotification}
          onValueChange={(v) => {
            settings.set("liveTripNotification", v);
            if (v) tripNotification.requestPermissions().catch(() => undefined);
          }}
        />
        <SwitchRow label={t("settings.useMockAdapter")} value={settings.useMockAdapter} onValueChange={(v) => setSimulatedAdapter(v).catch(() => undefined)} />
        <Hint>{t("settings.useMockAdapterHint")}</Hint>
        {legacySimulatedDataRemovable() && (
          <ListRow
            icon="delete-sweep-outline"
            title={t("settings.simCleanup.title")}
            onPress={() =>
              Alert.alert(t("settings.simCleanup.title"), t("settings.simCleanup.body"), [
                { text: t("common.cancel"), style: "cancel" },
                {
                  text: t("settings.simCleanup.confirm"),
                  style: "destructive",
                  onPress: () => {
                    removeLegacySimulatedData();
                    Alert.alert(t("settings.simCleanup.done"));
                    router.push("/garage");
                  },
                },
              ])
            }
          />
        )}
        <ListRow
          title={settings.lastAdapterId
            ? t("settings.rememberedAdapter", { name: settings.lastAdapterName ?? settings.lastAdapterId })
            : t("settings.noRememberedAdapter")}
          trailing={settings.lastAdapterId != null ? (
            <SecondaryButton
              size="sm"
              label={t("settings.forgetAdapter")}
              onPress={() => {
                settings.set("lastAdapterId", null);
                settings.set("lastAdapterName", null);
              }}
            />
          ) : undefined}
        />
      </Section>

      <Section title={t("settings.units")}>
        <SegmentRow<UnitSystem>
          label={t("settings.unitSystem")}
          value={settings.unitSystem}
          options={[
            { value: "metric", label: t("units.metric") },
            { value: "imperial", label: t("units.imperial") },
          ]}
          onChange={(v) => settings.set("unitSystem", v)}
        />
        <SegmentRow<TemperatureUnit>
          label={t("settings.temperatureUnit")}
          value={settings.temperatureUnit}
          options={[
            { value: "celsius", label: "°C" },
            { value: "fahrenheit", label: "°F" },
          ]}
          onChange={(v) => settings.set("temperatureUnit", v)}
        />
        <SegmentRow<ConsumptionUnit>
          label={t("settings.consumptionUnit")}
          value={settings.consumptionUnit}
          options={[
            { value: "l100km", label: "L/100km" },
            { value: "kmPerL", label: "km/L" },
            { value: "mpgUS", label: "mpg" },
          ]}
          onChange={(v) => settings.set("consumptionUnit", v)}
        />
        <SegmentRow<PressureUnit>
          label={t("settings.pressureUnit")}
          value={settings.pressureUnit}
          options={[
            { value: "kpa", label: "kPa" },
            { value: "bar", label: "bar" },
            { value: "psi", label: "psi" },
          ]}
          onChange={(v) => settings.set("pressureUnit", v)}
        />
        <SegmentRow
          label={t("settings.language")}
          value={settings.languageCode}
          options={[
            { value: "en", label: "English" },
            { value: "tr", label: "Türkçe" },
          ]}
          onChange={(v) => {
            settings.set("languageCode", v);
            i18n.changeLanguage(v);
          }}
        />
      </Section>

      <Section title="">
        <ListRow icon="tune-variant" title={t("settings.calibration")} onPress={() => router.push("/calibration")} />
        <ListRow icon="garage" title={t("garage.title")} onPress={() => router.push("/garage")} />
        <ListRow icon="car-cog" title={t("settings.vehicleProfile")} onPress={() => router.push("/vehicle-profile")} />
        <ListRow icon="book-search" title={t("settings.dtcCatalog")} onPress={() => router.push("/dtc-catalog")} />
        <ListRow icon="code-braces" title={t("settings.mode22Raw")} onPress={() => router.push("/mode22-raw")} />
        <ListRow icon="clipboard-check-outline" title={t("settings.capabilities")} onPress={() => router.push("/capability-scan")} />
      </Section>

      <GaugeSettingsSection />

      <Section title={t("settings.aboutVehicle")}>
        <InputRow
          label={t("settings.tankCapacity")}
          value={String(settings.tankCapacityL)}
          onChangeText={(v) => {
            const n = parseFloat(v.replace(",", "."));
            if (!Number.isNaN(n)) settings.set("tankCapacityL", n);
          }}
          keyboardType="decimal-pad"
        />
        <ListRow title={t("settings.pricePerLiterManual")} value={Formatters.currency(settings.pricePerLiter, settings.currencyCode)} />
        <Hint>{t("settings.pricePerLiterHint")}</Hint>
        <InputRow label={t("settings.currency")} value={settings.currencyCode} onChangeText={(v) => settings.set("currencyCode", v.toUpperCase())} />
        <SegmentRow<FuelType>
          label={t("settings.fuelType")}
          value={settings.fuelType}
          options={[
            { value: "gasoline", label: t("fuelType.gasoline") },
            { value: "diesel", label: t("fuelType.diesel") },
            { value: "lpg", label: t("fuelType.lpg") },
          ]}
          onChange={(v) => settings.set("fuelType", v)}
        />
      </Section>

      <Section title={t("settings.fuelPrices")}>
        <LiveFuelPricesSection />
      </Section>

      <Section title={t("settings.vehicle")}>
        <SwitchRow label={t("settings.autoRecordTrips")} value={settings.autoRecordTrips} onValueChange={(v) => settings.set("autoRecordTrips", v)} />
        <SwitchRow
          label={t("settings.enableAlerts")}
          value={settings.enableAlerts}
          onValueChange={(v) => {
            settings.set("enableAlerts", v);
            if (!v) disableAppAlertsImmediately();
          }}
        />
        <SwitchRow
          label={t("settings.spokenAlerts")}
          value={settings.spokenAlerts}
          onValueChange={(v) => {
            settings.set("spokenAlerts", v);
            if (!v) stopSpokenAlertOutput();
          }}
        />
      </Section>

      <Section title={t("driveMode.title")}>
        <ListRow icon="steering" title={t("driveMode.open")} onPress={() => router.push("/drive-mode")} />
        <SwitchRow label={t("driveMode.autoOpen")} value={settings.driveModeAutoOpen} onValueChange={(v) => settings.set("driveModeAutoOpen", v)} />
        <Hint>{t("driveMode.autoOpenHint")}</Hint>
      </Section>

      <Section title={t("settings.care.protection")}>
        <SwitchRow label={t("settings.care.overheatWatchdog")} value={settings.careOverheatWatchdog} onValueChange={(v) => settings.set("careOverheatWatchdog", v)} />
        <SwitchRow label={t("settings.care.coldShield")} value={settings.careColdShield} onValueChange={(v) => settings.set("careColdShield", v)} />
        <SegmentRow<"auto" | "always" | "off">
          label={t("settings.care.thermalShock")}
          value={settings.careThermalShock}
          options={[
            { value: "auto", label: t("settings.care.auto") },
            { value: "always", label: t("settings.care.always") },
            { value: "off", label: t("settings.care.off") },
          ]}
          onChange={(v) => settings.set("careThermalShock", v)}
        />
        <SwitchRow label={t("settings.care.batteryGuardian")} value={settings.careBatteryGuardian} onValueChange={(v) => settings.set("careBatteryGuardian", v)} />
        <SwitchRow label={t("settings.care.fuelTrimMonitor")} value={settings.careFuelTrimMonitor} onValueChange={(v) => settings.set("careFuelTrimMonitor", v)} />
        <SwitchRow label={t("settings.care.thermostatWatch")} value={settings.careThermostatWatch} onValueChange={(v) => settings.set("careThermostatWatch", v)} />
        <SwitchRow label={t("settings.care.airflowWatch")} value={settings.careAirflowWatch} onValueChange={(v) => settings.set("careAirflowWatch", v)} />
        <SegmentRow<"early" | "balanced" | "calm">
          label={t("settings.care.sensitivity")}
          value={settings.careSensitivity}
          options={[
            { value: "early", label: t("settings.care.early") },
            { value: "balanced", label: t("settings.care.balanced") },
            { value: "calm", label: t("settings.care.calm") },
          ]}
          onChange={(v) => settings.set("careSensitivity", v)}
        />
      </Section>

      <Section title={t("settings.care.coaching")}>
        <SwitchRow label={t("settings.care.ecoCoach")} value={settings.careEcoCoach} onValueChange={(v) => settings.set("careEcoCoach", v)} />
        <SwitchRow label={t("settings.care.gearCoach")} value={settings.careGearCoach} onValueChange={(v) => settings.set("careGearCoach", v)} />
        <SwitchRow label={t("settings.care.spokenCues")} value={settings.careSpokenCues} onValueChange={(v) => settings.set("careSpokenCues", v)} />
        <SegmentRow<"low" | "normal" | "high">
          label={t("settings.care.cueFrequency")}
          value={settings.careCueFrequency}
          options={[
            { value: "low", label: t("settings.care.low") },
            { value: "normal", label: t("settings.care.normalFreq") },
            { value: "high", label: t("settings.care.high") },
          ]}
          onChange={(v) => settings.set("careCueFrequency", v)}
        />
        <SwitchRow label={t("settings.care.positiveTones")} value={settings.carePositiveTones} onValueChange={(v) => settings.set("carePositiveTones", v)} />
      </Section>

      <Section title={t("settings.care.motivation")}>
        <SwitchRow label={t("settings.care.weeklyChallenges")} value={settings.careWeeklyChallenges} onValueChange={(v) => settings.set("careWeeklyChallenges", v)} />
        <SwitchRow label={t("settings.care.badgesStreak")} value={settings.careBadgesStreak} onValueChange={(v) => settings.set("careBadgesStreak", v)} />
        <SwitchRow label={t("settings.care.tripSummaryCard")} value={settings.careTripSummaryCard} onValueChange={(v) => settings.set("careTripSummaryCard", v)} />
        <SwitchRow label={t("settings.care.hideLocationSharing")} value={settings.careHideLocationSharing} onValueChange={(v) => settings.set("careHideLocationSharing", v)} />
      </Section>

      <Section title={t("settings.care.maintenance")}>
        <SwitchRow label={t("settings.care.adaptiveIntervals")} value={settings.careAdaptiveIntervals} onValueChange={(v) => settings.set("careAdaptiveIntervals", v)} />
        <SwitchRow label={t("settings.care.showSeverityFactor")} value={settings.careShowSeverityFactor} onValueChange={(v) => settings.set("careShowSeverityFactor", v)} />
      </Section>

      <Section title={t("widget.title")}>
        <ListRow icon="widgets-outline" title={t("widget.title")} subtitle={t("widget.settingsHint")} onPress={() => router.push("/widgets")} />
      </Section>

      <Section title={t("backup.section")}>
        <BackupRows />
      </Section>

      <Section title={t("cloud.title")}>
        <ListRow icon="cloud-sync-outline" title={t("cloud.open")} subtitle={t("cloud.intro")} onPress={() => router.push("/cloud-sync")} />
      </Section>

      <Section>
        <ListRow
          icon="file-delimited-outline"
          title={t("settings.exportAllCSV")}
          onPress={async () => {
            const all = await tripRepository.trips({ start: 0, end: Date.now() });
            const uri = await exportTripsCSV(all);
            if (uri && (await Sharing.isAvailableAsync())) await Sharing.shareAsync(uri);
          }}
        />
      </Section>
      <DangerButton label={t("settings.resetData")} onPress={() => tripRepository.deleteAll()} />
    </Screen>
  );
}

/**
 * Backup and restore.
 *
 * Restoring is destructive in a way exporting is not, so it always states what
 * the file holds and asks how to apply it before touching anything.
 */
function BackupRows() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [busy, setBusy] = useState<"export" | "restore" | undefined>();

  const runExport = async () => {
    if (busy) return;
    setBusy("export");
    try {
      const uri = await exportBackup();
      if (!uri) Alert.alert(t("backup.failedTitle"), t("backup.exportFailedBody"));
    } finally {
      setBusy(undefined);
    }
  };

  const runRestore = async () => {
    if (busy) return;
    setBusy("restore");
    try {
      const picked = await pickBackup();
      if (!picked.ok) {
        if (picked.problem !== "cancelled") {
          Alert.alert(t("backup.failedTitle"), t(`backup.problem.${picked.problem}`));
        }
        return;
      }

      const summary = describeBackup(picked.payload)
        .slice(0, 4)
        .map((entry) => t("backup.rowCount", { table: t(`backup.table.${entry.table}`, { defaultValue: entry.table }), count: entry.rows }))
        .join("\n");
      const taken = picked.payload.createdAt
        ? new Date(picked.payload.createdAt).toLocaleString()
        : t("backup.unknownDate");

      Alert.alert(
        t("backup.restoreTitle"),
        t("backup.restoreBody", { date: taken, summary }),
        [
          { text: t("common.cancel"), style: "cancel" },
          { text: t("backup.merge"), onPress: () => finish(applyBackup(picked.payload, "merge")) },
          {
            text: t("backup.replace"),
            style: "destructive",
            onPress: () =>
              Alert.alert(t("backup.replaceConfirmTitle"), t("backup.replaceConfirmBody"), [
                { text: t("common.cancel"), style: "cancel" },
                {
                  text: t("backup.replace"),
                  style: "destructive",
                  onPress: () => finish(applyBackup(picked.payload, "replace")),
                },
              ]),
          },
        ]
      );
    } finally {
      setBusy(undefined);
    }
  };

  const finish = (outcome: RestoreOutcome) => {
    if (!outcome.ok) {
      Alert.alert(t("backup.failedTitle"), t("backup.problem.failed"));
      return;
    }
    Alert.alert(
      t("backup.restoredTitle"),
      t("backup.restoredBody", { inserted: outcome.inserted ?? 0, skipped: outcome.skipped ?? 0 })
    );
  };

  return (
    <Divided>
      <ListRow
        icon="content-save-outline"
        title={t("backup.export")}
        subtitle={t("backup.exportHint")}
        onPress={runExport}
        trailing={busy === "export" ? <ActivityIndicator size="small" color={colors.accent} /> : undefined}
      />
      <ListRow
        icon="backup-restore"
        title={t("backup.restore")}
        subtitle={t("backup.restoreHint")}
        onPress={runRestore}
        trailing={busy === "restore" ? <ActivityIndicator size="small" color={colors.accent} /> : undefined}
      />
    </Divided>
  );
}

function LiveFuelPricesSection() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const prices = useRemoteFuelPrices();
  const [refreshing, setRefreshing] = useState(false);

  const refresh = async () => {
    setRefreshing(true);
    try {
      await fetchAndApplyFuelPrices();
    } finally {
      setRefreshing(false);
    }
  };

  const rows: Array<{ type: FuelType; value: number | undefined }> = [
    { type: "gasoline", value: prices.gasoline },
    { type: "diesel", value: prices.diesel },
    { type: "lpg", value: prices.lpg },
  ];

  return (
    <Divided>
      {rows.map((row) => (
        <ListRow
          key={row.type}
          title={t(`fuelType.${row.type}`)}
          value={row.value != null ? Formatters.currency(row.value, prices.currencyCode ?? "TRY") : t("settings.fuelPrices.none")}
        />
      ))}
      <ListRow
        title={prices.lastFetchedAt
          ? t("settings.fuelPrices.updated", { time: new Date(prices.lastFetchedAt).toLocaleString() })
          : t("settings.fuelPrices.neverUpdated")}
        onPress={refresh}
        icon="refresh"
        trailing={refreshing ? <ActivityIndicator size="small" color={colors.accent} /> : undefined}
      />
      <Hint>{t("settings.fuelPrices.attribution")}</Hint>
    </Divided>
  );
}

/** Per-vehicle dial limits. 0 means "use the vehicle profile default". */
function GaugeSettingsSection() {
  const { t } = useTranslation();
  const settings = useAppSettings();
  const profile = useVehicleProfile();
  const imperial = settings.unitSystem === "imperial";
  const dial = CM.dialOverrides(settings);
  const rpmMax = CM.rpmScale(profile.redlineRpm, dial).max;
  const none = { value: 0, label: t("settings.gauges.default") };
  const rpmText = (n: number) => String(n);
  const redlineChoices = CM.redlineOptions(rpmMax);
  const custom = dial.speedMaxKmh != null || dial.rpmMax != null || dial.redlineRpm != null;
  return (
    <Section title={t("settings.gauges")}>
      <SegmentRow<number>
        label={`${t("settings.gauges.speedMax")} (${imperial ? "mph" : "km/h"})`}
        value={dial.speedMaxKmh ?? 0}
        options={[none, ...CM.SPEED_MAX_OPTIONS_KMH.map((k) => ({ value: k, label: String(CM.speedMaxDisplay(k, settings.unitSystem)) }))]}
        onChange={(v) => settings.set("dialSpeedMaxKmh", v)}
      />
      <SegmentRow<number>
        label={`${t("settings.gauges.rpmMax")} (${t("unit.rpm")})`}
        value={dial.rpmMax ?? 0}
        options={[none, ...CM.RPM_MAX_OPTIONS.map((r) => ({ value: r, label: rpmText(r) }))]}
        onChange={(v) => settings.set("dialRpmMax", v)}
      />
      <SegmentRow<number>
        label={`${t("settings.gauges.redline")} (${t("unit.rpm")})`}
        value={dial.redlineRpm ?? 0}
        options={[none, ...redlineChoices.map((r) => ({ value: r, label: rpmText(r) }))]}
        onChange={(v) => settings.set("dialRedlineRpm", v)}
      />
      <Hint>{t("settings.gauges.hint")}</Hint>
      {custom && (
        <ListRow
          icon="restore"
          title={t("settings.gauges.reset")}
          onPress={() => {
            settings.set("dialSpeedMaxKmh", 0);
            settings.set("dialRpmMax", 0);
            settings.set("dialRedlineRpm", 0);
          }}
        />
      )}
    </Section>
  );
}
