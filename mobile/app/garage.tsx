import React, { useEffect, useState } from "react";
import { View, Text, StyleSheet, TextInput, Alert } from "react-native";
import { Screen, Section, SectionHeader, ListRow, GlassCard, Button, IconButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, ITALIC_NUM } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { useGarage } from "@/core/vehicle/useGarage";
import { liveOdometerKm, setOdometerReading } from "@/core/vehicle/liveOdometer";
import {
  displayedOdometerKm,
  type GarageVehicle,
  type UnassignedHistory,
} from "@/core/vehicle/vehicleRepository";

export default function GarageScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const vehicles = useGarage((s) => s.vehicles);
  const activeId = useGarage((s) => s.activeId);
  const load = useGarage((s) => s.load);
  const setActive = useGarage((s) => s.setActive);
  const addVehicle = useGarage((s) => s.addVehicle);
  const removeVehicle = useGarage((s) => s.removeVehicle);
  const adoptHistory = useGarage((s) => s.adoptHistory);
  const [newName, setNewName] = useState("");

  /**
   * The one moment the existing history can be placed. Everything recorded
   * before the user described a car belongs to nobody; only they know whether
   * it was driven in this one, so it is asked rather than assumed.
   */
  const offerToAdopt = (vehicle: GarageVehicle, counts: UnassignedHistory) => {
    const parts = [
      counts.trips > 0 ? t("garage.adopt.trips", { count: counts.trips }) : undefined,
      counts.refuels > 0 ? t("garage.adopt.refuels", { count: counts.refuels }) : undefined,
      counts.codes > 0 ? t("garage.adopt.codes", { count: counts.codes }) : undefined,
    ].filter(Boolean);

    Alert.alert(
      t("garage.adopt.title", { name: vehicle.name }),
      t("garage.adopt.body", { summary: parts.join(", ") }),
      [
        { text: t("garage.adopt.keepSeparate"), style: "cancel" },
        { text: t("garage.adopt.move"), onPress: () => adoptHistory(vehicle.id).catch(() => undefined) },
      ]
    );
  };

  useEffect(() => {
    load().catch(() => undefined);
  }, [load]);

  const confirmRemove = (vehicle: GarageVehicle) => {
    Alert.alert(t("garage.removeTitle", { name: vehicle.name }), t("garage.removeBody"), [
      { text: t("common.cancel"), style: "cancel" },
      {
        text: t("common.delete"),
        style: "destructive",
        onPress: async () => {
          const removed = await removeVehicle(vehicle.id);
          if (!removed) Alert.alert(t("garage.lastVehicleTitle"), t("garage.lastVehicleBody"));
        },
      },
    ]);
  };

  return (
    <Screen back title={t("garage.title")} subtitle={t("garage.intro")}>
      <Section>
        {vehicles.map((v) => {
          const isActive = v.id === activeId;
          return (
            <ListRow
              key={v.id}
              icon={isActive ? "car" : "car-outline"}
              title={v.name}
              subtitle={`${Formatters.distance(liveOdometerKm(v), settings)}${v.vin ? ` · ${v.vin}` : ""}`}
              onPress={() => setActive(v.id)}
              chevron={false}
              trailing={
                <>
                  {isActive && <MaterialCommunityIcons name="check" size={20} color={colors.accent} />}
                  <IconButton icon="trash-can-outline" size={34} accessibilityLabel={t("common.delete")} onPress={() => confirmRemove(v)} />
                </>
              }
            />
          );
        })}
      </Section>

      <View>
        <SectionHeader title={t("garage.addTitle")} />
        <GlassCard padding={DSSpace.s3}>
          <View style={styles.addRow}>
            <TextInput
              value={newName}
              onChangeText={setNewName}
              placeholder={t("garage.namePlaceholder")}
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={{ color: colors.contentPrimary, flex: 1, padding: DSSpace.s2, fontSize: 15 }}
            />
            <Button
              size="sm"
              label={t("garage.add")}
              disabled={newName.trim().length === 0}
              onPress={async () => {
                const { vehicle, offerAdoption, unassigned } = await addVehicle(newName.trim());
                setNewName("");
                await setActive(vehicle.id);
                if (offerAdoption) offerToAdopt(vehicle, unassigned);
              }}
            />
          </View>
        </GlassCard>
      </View>

      <View>
        <SectionHeader title={t("garage.odometer")} />
        <OdometerEditor />
      </View>
    </Screen>
  );
}

/** The odometer we accumulate from recorded trips rarely matches the dash, so the
 * user sets the real reading and we store the difference as an offset. */
function OdometerEditor() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const vehicles = useGarage((s) => s.vehicles);
  const activeId = useGarage((s) => s.activeId);
  const vehicle = vehicles.find((v) => v.id === activeId);
  const [draft, setDraft] = useState("");

  useEffect(() => {
    if (vehicle) setDraft(String(Math.round(displayedOdometerKm(vehicle))));
  }, [vehicle?.id, vehicle?.odometerKm, vehicle?.odometerOffsetKm]);

  if (!vehicle) return null;

  const save = () => {
    const entered = parseFloat(draft.replace(",", "."));
    if (Number.isNaN(entered)) return;
    setOdometerReading(vehicle.id, entered).catch(() => undefined);
  };

  return (
    <GlassCard padding={DSSpace.s3}>
      <View style={styles.addRow}>
        <TextInput
          value={draft}
          onChangeText={setDraft}
          onBlur={save}
          keyboardType="decimal-pad"
          selectionColor={colors.accent}
          style={[ITALIC_NUM, { color: colors.contentPrimary, flex: 1, fontSize: 24, paddingVertical: DSSpace.s2 }]}
        />
        <Text style={{ color: colors.contentSecondary, fontSize: 15 }}>
          {settings.unitSystem === "metric" ? "km" : "mi"}
        </Text>
        <Button size="sm" label={t("common.save")} onPress={save} />
      </View>
      <Text style={{ color: colors.contentTertiary, fontSize: 11, paddingTop: DSSpace.s2 }}>{t("garage.odometerHint")}</Text>
    </GlassCard>
  );
}

const styles = StyleSheet.create({
  addRow: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3 },
});
