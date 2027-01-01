import React, { useMemo } from "react";
import { View, Text, Modal, ScrollView, StyleSheet, useWindowDimensions } from "react-native";
import { AmbientBackground, PressableScale, SecondaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSSpace, DSRadius, ITALIC_NUM } from "@/design/tokens";
import { useAppSettings } from "@/core/settings/appSettings";
import { CLUSTER_DESIGNS, nameKey, descKey, type ClusterDesignId } from "@/core/dashboard/clusterDesign";
import { ClusterView } from "./ClusterView";
import { demoClusterModel } from "./useClusterModel";

interface Props {
  visible: boolean;
  selected: ClusterDesignId;
  onSelect: (id: ClusterDesignId) => void;
  onClose: () => void;
}

export function ClusterPickerSheet({ visible, selected, onSelect, onClose }: Props) {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const { width: winW } = useWindowDimensions();
  const model = useMemo(() => demoClusterModel(settings, t), [settings, t]);
  const gap = DSSpace.cardGap;
  const cardW = (winW - 2 * DSSpace.screenEdge - gap) / 2;
  return (
    <Modal visible={visible} animationType="slide" onRequestClose={onClose}>
      <View style={[styles.container, { backgroundColor: colors.canvas }]}>
        <AmbientBackground />
        <View style={styles.header}>
          <Text style={[styles.title, ITALIC_NUM, { color: colors.contentPrimary }]}>{t("cluster.picker.title")}</Text>
          <SecondaryButton size="sm" label={t("common.done")} onPress={onClose} />
        </View>
        <ScrollView contentContainerStyle={[styles.grid, { gap, paddingHorizontal: DSSpace.screenEdge }]}>
          {visible &&
            CLUSTER_DESIGNS.map((id) => (
              <PressableScale
                key={id}
                accessibilityRole="button"
                accessibilityState={{ selected: id === selected }}
                onPress={() => {
                  onSelect(id);
                  onClose();
                }}
                style={{
                  width: cardW,
                  borderRadius: DSRadius.card + 2,
                  borderWidth: 2,
                  borderColor: id === selected ? colors.accent : "transparent",
                  paddingBottom: DSSpace.s2,
                }}
              >
                <ClusterView design={id} model={model} width={cardW - 4} />
                <Text style={{ color: colors.contentPrimary, fontWeight: "700", marginTop: DSSpace.s2, paddingHorizontal: 4 }}>{t(nameKey(id))}</Text>
                <Text style={{ color: colors.contentSecondary, fontSize: 12, paddingHorizontal: 4 }}>{t(descKey(id))}</Text>
              </PressableScale>
            ))}
        </ScrollView>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, paddingTop: 60 },
  header: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", paddingHorizontal: DSSpace.screenEdge, marginBottom: DSSpace.s3 },
  title: { fontSize: 24 },
  grid: { flexDirection: "row", flexWrap: "wrap", paddingBottom: DSSpace.s8 },
});
