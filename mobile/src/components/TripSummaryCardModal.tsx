import React, { useRef } from "react";
import { View, Modal, StyleSheet } from "react-native";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import * as Sharing from "expo-sharing";
import ViewShot, { type ViewShotRef } from "react-native-view-shot";
import { useTheme } from "@/design/theme";
import { DSSpace, withAlpha } from "@/design/tokens";
import { useCareCoordinator } from "@/core/care/careCoordinator";
import { TripSummaryCardView } from "./TripSummaryCardView";

export function TripSummaryCardModal() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const model = useCareCoordinator((s) => s.tripSummaryCard);
  const dismiss = useCareCoordinator((s) => s.dismissTripCard);
  const shotRef = useRef<ViewShotRef>(null);

  const share = async () => {
    const uri = await shotRef.current?.capture?.();
    if (uri && (await Sharing.isAvailableAsync())) await Sharing.shareAsync(uri);
  };

  return (
    <Modal visible={!!model} animationType="slide" transparent onRequestClose={dismiss}>
      <View style={[styles.backdrop, { backgroundColor: withAlpha(colors.canvas, 0.85) }]}>
        {model && (
          <>
            <ViewShot ref={shotRef} options={{ format: "png", quality: 1 }}>
              <TripSummaryCardView model={model} />
            </ViewShot>
            <View style={styles.buttonRow}>
              <SecondaryButton label={t("common.done")} onPress={dismiss} />
              <PrimaryButton icon="share-variant" label={t("common.share", { defaultValue: "Share" })} onPress={share} />
            </View>
          </>
        )}
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, alignItems: "center", justifyContent: "center", gap: DSSpace.s4 },
  buttonRow: { flexDirection: "row", gap: DSSpace.s3, marginTop: DSSpace.s4 },
});
