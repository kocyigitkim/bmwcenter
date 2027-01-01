import React, { useState } from "react";
import { ActivityIndicator } from "react-native";
import { Screen, Section, ListRow, Hint, InputRow, ChipGroup, SwitchRow } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { useAppSettings, type FuelType } from "@/core/settings/appSettings";
import { useOBDStore } from "@/core/obd/obdService";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import { coolantNormalTopC, coolantWatchC } from "@/core/vehicle/vehicleProfile";
import { VehiclePickerSheet } from "@/components/VehiclePickerSheet";
import { isSimulated } from "@/core/session/scope";

const FUEL_TYPES: FuelType[] = ["gasoline", "diesel", "lpg"];

export default function VehicleProfileScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const readVIN = useOBDStore((s) => s.readVIN);
  const connection = useOBDStore((s) => s.connection);
  const [reading, setReading] = useState(false);
  const [pickerOpen, setPickerOpen] = useState(false);
  const profile = useVehicleProfile();

  const onReadVIN = async () => {
    setReading(true);
    try {
      const vin = await readVIN();
      if (vin && !isSimulated()) settings.set("lastVIN", vin);
    } finally {
      setReading(false);
    }
  };

  const numberField = (key: "tankCapacityL" | "displacementL") => (v: string) => {
    const n = parseFloat(v.replace(",", "."));
    if (!Number.isNaN(n)) settings.set(key, n);
  };

  return (
    <Screen back title={t("settings.vehicle")}>
      <Section title={t("settings.vehicle.identity")}>
        <InputRow
          label={t("settings.vehicle.identity")}
          value={settings.vehicleName}
          onChangeText={(v) => settings.set("vehicleName", v)}
          placeholder={t("settings.vehicle.placeholderName")}
          textAlign="left"
        />
      </Section>

      <Section title={t("settings.vehicle.model")}>
        <ListRow
          title={settings.vehicleMake
            ? `${settings.vehicleMake}${settings.vehicleModel ? ` ${settings.vehicleModel}` : ""}`
            : t("settings.vehicle.pickMake")}
          subtitle={`${profile.engineLabel} · ${t("settings.vehicle.confidence", { value: profile.overallConfidence.toUpperCase() })}`}
          onPress={() => setPickerOpen(true)}
        />
        <Hint>
          {t("settings.vehicle.thermalSummary", {
            thermostat: Math.round(profile.thermostatOpenC.value),
            normal: Math.round(coolantNormalTopC(profile)),
            warn: Math.round(coolantWatchC(profile)),
          })}
        </Hint>
      </Section>

      <VehiclePickerSheet
        visible={pickerOpen}
        onClose={() => setPickerOpen(false)}
        onSelect={(make, entry) => {
          settings.set("vehicleMake", make);
          settings.set("vehicleModel", entry?.model ?? "");
          settings.set("vehicleProfileId", entry?.id ?? "");
          if (entry?.fuel) settings.set("fuelType", entry.fuel);
          if (entry?.displacementL != null) settings.set("displacementL", entry.displacementL);
          if (entry?.tankL != null) settings.set("tankCapacityL", entry.tankL);
        }}
      />

      <Section title={t("settings.vehicle.vin")}>
        <InputRow
          label={t("settings.vehicle.vin")}
          value={settings.lastVIN}
          onChangeText={(v) => settings.set("lastVIN", v.toUpperCase())}
          autoCapitalize="characters"
          autoCorrect={false}
          style={{ fontFamily: "Menlo" }}
        />
        <ListRow
          icon="car-connected"
          title={t("settings.vehicle.readVIN")}
          onPress={connection.status !== "connected" || reading ? undefined : onReadVIN}
          trailing={reading ? <ActivityIndicator size="small" color={colors.accent} /> : undefined}
        />
      </Section>

      <Section title={t("settings.vehicle.overrides")}>
        <ChipGroup<FuelType>
          label={t("settings.fuelType")}
          value={settings.fuelType}
          options={FUEL_TYPES.map((ft) => ({ value: ft, label: t(`fuelType.${ft}`) }))}
          onChange={(v) => settings.set("fuelType", v)}
        />
        <SwitchRow label={t("settings.vehicle.isTurbo")} value={settings.isTurbo} onValueChange={(v) => settings.set("isTurbo", v)} />
        <InputRow label={t("settings.tankCapacity")} value={String(settings.tankCapacityL)} onChangeText={numberField("tankCapacityL")} keyboardType="decimal-pad" />
        <InputRow label={t("settings.displacement")} value={String(settings.displacementL)} onChangeText={numberField("displacementL")} keyboardType="decimal-pad" />
      </Section>
    </Screen>
  );
}
