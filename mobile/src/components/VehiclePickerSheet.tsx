import React, { useMemo, useState } from "react";
import { View, Text, Modal, ScrollView, StyleSheet, TextInput } from "react-native";
import { AmbientBackground, GlassCard, ScreenHeader, glassSurface } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, DSRadius } from "@/design/tokens";
import {
  allMakes,
  engineLabelFor,
  loadBundledPack,
  modelsForMake,
  type ModelEntry,
} from "@/core/vehicle/vehicleProfilePack";

interface Props {
  visible: boolean;
  onClose: () => void;
  /** `entry` is undefined when the user picks a make with no specific model — the brand
   * layer still gives better thresholds than the generic archetype. */
  onSelect: (make: string, entry: ModelEntry | undefined) => void;
}

export function VehiclePickerSheet({ visible, onClose, onSelect }: Props) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const pack = useMemo(() => loadBundledPack(), []);
  const [query, setQuery] = useState("");
  const [make, setMake] = useState<string | undefined>(undefined);

  const makes = useMemo(() => {
    const all = allMakes(pack);
    const q = query.trim().toLowerCase();
    return q ? all.filter((m) => m.toLowerCase().includes(q)) : all;
  }, [pack, query]);

  const models = useMemo(() => (make ? modelsForMake(pack, make) : []), [pack, make]);

  const close = () => {
    setMake(undefined);
    setQuery("");
    onClose();
  };

  return (
    <Modal visible={visible} animationType="slide" onRequestClose={close}>
      <View style={{ flex: 1, backgroundColor: colors.canvas }}>
        <AmbientBackground />
        <View style={styles.header}>
          <ScreenHeader onBack={make ? () => setMake(undefined) : close} title={make ?? t("settings.vehicle.pickMake")} />
        </View>

        {!make && (
          <TextInput
            value={query}
            onChangeText={setQuery}
            placeholder={t("settings.vehicle.searchMake")}
            placeholderTextColor={colors.contentTertiary}
            autoCorrect={false}
            selectionColor={colors.accent}
            style={[styles.search, { color: colors.contentPrimary, ...glassSurface(colors) }]}
          />
        )}

        <ScrollView contentContainerStyle={{ padding: DSSpace.screenEdge, gap: DSSpace.s2 }}>
          {!make &&
            makes.map((m) => (
              <GlassCard key={m} padding={14} onPress={() => setMake(m)}>
                <View style={styles.row}>
                  <Text style={{ color: colors.contentPrimary, flex: 1 }}>{m}</Text>
                  <MaterialCommunityIcons name="chevron-right" size={18} color={colors.contentTertiary} />
                </View>
              </GlassCard>
            ))}

          {make && (
            <>
              <GlassCard
                padding={14}
                onPress={() => {
                  onSelect(make, undefined);
                  close();
                }}
              >
                <Text style={{ color: colors.contentPrimary }}>{t("settings.vehicle.makeOnly")}</Text>
                <Text style={{ color: colors.contentTertiary, fontSize: 11 }}>{t("settings.vehicle.makeOnlyHint")}</Text>
              </GlassCard>
              {models.map((entry) => (
                <GlassCard
                  key={entry.id}
                  padding={14}
                  onPress={() => {
                    onSelect(make, entry);
                    close();
                  }}
                >
                  <Text style={{ color: colors.contentPrimary, fontWeight: "600" }}>{entry.model}</Text>
                  <Text style={{ color: colors.contentSecondary, fontSize: 11 }}>
                    {engineLabelFor(entry)} · {t("settings.vehicle.thermostat", { value: entry.tstat })}
                  </Text>
                </GlassCard>
              ))}
            </>
          )}
        </ScrollView>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  header: { padding: DSSpace.screenEdge, paddingTop: DSSpace.s8 },
  search: { marginHorizontal: DSSpace.screenEdge, padding: DSSpace.s3, borderRadius: DSRadius.glass },
  row: { flexDirection: "row", alignItems: "center" },
});
