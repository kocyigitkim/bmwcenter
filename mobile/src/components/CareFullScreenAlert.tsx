import React from "react";
import { View, Text, Modal, StyleSheet } from "react-native";
import { PressableScale } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, withAlpha } from "@/design/tokens";
import { useCareCoordinator } from "@/core/care/careCoordinator";

/** Full-screen modal interrupt for critical Care cues (overheat, coolant) — a phone
 * chip alone is too easy to miss while driving. */
export function CareFullScreenAlert() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const cue = useCareCoordinator((s) => s.fullScreenCue);
  const dismiss = useCareCoordinator((s) => s.dismissFullScreenCue);

  return (
    <Modal visible={!!cue} animationType="fade" transparent>
      <View style={[styles.backdrop, { backgroundColor: colors.semCritical }]}>
        <MaterialCommunityIcons name="alert-octagon" size={64} color={colors.onAccent} />
        <Text style={[styles.text, { color: colors.onAccent }]}>{cue?.text}</Text>
        <PressableScale accessibilityRole="button" onPress={dismiss} style={[styles.button, { borderColor: colors.onAccent, backgroundColor: withAlpha(colors.onAccent, 0.18) }]}>
          <Text style={[styles.buttonText, { color: colors.onAccent }]}>{t("common.done")}</Text>
        </PressableScale>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, alignItems: "center", justifyContent: "center", padding: DSSpace.screenEdge * 2 },
  text: { fontSize: 22, fontWeight: "700", fontStyle: "italic", textAlign: "center", marginTop: DSSpace.s6, marginBottom: DSSpace.s8 },
  button: { borderWidth: 1, paddingHorizontal: 32, paddingVertical: 14, borderRadius: 999 },
  buttonText: { fontWeight: "700", fontSize: 16 },
});
