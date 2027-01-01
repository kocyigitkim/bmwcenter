import React, { useEffect, useState } from "react";
import { View, Text, TextInput, StyleSheet } from "react-native";
import { SheetModal, AccentSwitch, PrimaryButton, SecondaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSSpace, ITALIC_NUM } from "@/design/tokens";
import { useEffectivePricePerLiter } from "@/core/fuel/effectivePrice";
import type { RefuelEntry } from "@/core/storage/models";

interface Props {
  visible: boolean;
  onClose: () => void;
  onSubmit: (entry: RefuelEntry) => void;
}

export function AddRefuelSheet({ visible, onClose, onSubmit }: Props) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const defaultPrice = useEffectivePricePerLiter();
  const [liters, setLiters] = useState("");
  const [pricePerLiter, setPricePerLiter] = useState(String(defaultPrice));

  useEffect(() => {
    if (visible) setPricePerLiter(String(defaultPrice));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [visible]);
  const [stationName, setStationName] = useState("");
  const [odometerKm, setOdometerKm] = useState("");
  const [note, setNote] = useState("");
  const [isFullTank, setIsFullTank] = useState(true);

  const litersNum = parseFloat(liters.replace(",", "."));
  const priceNum = parseFloat(pricePerLiter.replace(",", "."));
  const odometerNum = parseFloat(odometerKm.replace(",", "."));
  const valid = litersNum > 0 && priceNum > 0;

  const submit = () => {
    if (!valid) return;
    onSubmit({
      id: `refuel_${Date.now()}`,
      date: Date.now(),
      liters: litersNum,
      pricePerLiter: priceNum,
      totalCost: litersNum * priceNum,
      odometerKm: Number.isFinite(odometerNum) && odometerNum > 0 ? odometerNum : null,
      isFullTank,
      stationName: stationName || null,
      note: note || null,
    });
    setLiters("");
    setStationName("");
    setOdometerKm("");
    setNote("");
  };

  return (
    <SheetModal visible={visible} onClose={onClose}>
      <View>
          <Text style={[styles.title, ITALIC_NUM, { color: colors.contentPrimary }]}>{t("fuel.addRefuel")}</Text>

          <Field label={t("unit.liter")}>
            <TextInput
              value={liters}
              onChangeText={setLiters}
              keyboardType="decimal-pad"
              placeholder="0.00"
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
          </Field>

          <Field label={t("settings.pricePerLiter")}>
            <TextInput
              value={pricePerLiter}
              onChangeText={setPricePerLiter}
              keyboardType="decimal-pad"
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
          </Field>

          <Field label={t("fuel.station")}>
            <TextInput
              value={stationName}
              onChangeText={setStationName}
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
          </Field>

          <Field label={t("fuel.odometer")}>
            <TextInput
              value={odometerKm}
              onChangeText={setOdometerKm}
              keyboardType="decimal-pad"
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
          </Field>

          <Field label={t("common.note")}>
            <TextInput
              value={note}
              onChangeText={setNote}
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
          </Field>

          <View style={styles.switchRow}>
            <Text style={{ color: colors.contentPrimary }}>{t("fuel.fullTank")}</Text>
            <AccentSwitch value={isFullTank} onValueChange={setIsFullTank} />
          </View>

          <View style={styles.buttonRow}>
            <SecondaryButton label={t("common.cancel")} onPress={onClose} style={{ flex: 1 }} />
            <PrimaryButton label={t("fuel.addRefuel")} onPress={submit} disabled={!valid} style={{ flex: 1 }} />
          </View>
      </View>
    </SheetModal>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  const { colors } = useTheme();
  return (
    <View style={{ marginBottom: DSSpace.s3 }}>
      <Text style={{ color: colors.contentSecondary, fontSize: 12, marginBottom: 4 }}>{label}</Text>
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  title: { fontSize: 22, marginBottom: DSSpace.s4 },
  input: { borderWidth: 1, borderRadius: 14, padding: 12, fontSize: 16 },
  switchRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginBottom: DSSpace.s4 },
  buttonRow: { flexDirection: "row", gap: DSSpace.s3 },
});
