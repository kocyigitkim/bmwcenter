import React, { useMemo, useRef, useState } from "react";
import { View, Text, PanResponder, useWindowDimensions } from "react-native";
import { PressableScale } from "@/components/ui";
import Animated, { FadeIn, useReducedMotion } from "react-native-reanimated";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { useClusterDesign } from "@/core/dashboard/clusterDesignStore";
import { CLUSTER_DESIGNS, nameKey, stepDesign } from "@/core/dashboard/clusterDesign";
import { ClusterView } from "./ClusterView";
import { ClusterPickerSheet } from "./ClusterPickerSheet";
import { useClusterModel } from "./useClusterModel";

export function ClusterCard() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  const { width: winW, height: winH } = useWindowDimensions();
  const design = useClusterDesign((s) => s.design);
  const setDesign = useClusterDesign((s) => s.setDesign);
  const model = useClusterModel();
  const [pickerOpen, setPickerOpen] = useState(false);

  const designRef = useRef(design);
  designRef.current = design;
  const pan = useMemo(
    () =>
      PanResponder.create({
        onMoveShouldSetPanResponder: (_, g) => Math.abs(g.dx) > 16 && Math.abs(g.dx) > Math.abs(g.dy) * 1.5,
        onPanResponderTerminationRequest: () => false,
        onPanResponderRelease: (_, g) => {
          if (Math.abs(g.dx) > 40) setDesign(stepDesign(designRef.current, g.dx < 0 ? 1 : -1));
        },
      }),
    [setDesign]
  );

  const width = Math.min(winW - 2 * DSSpace.screenEdge, (winH * 0.6 * 300) / 380);
  const step = (dir: 1 | -1) => setDesign(stepDesign(design, dir));
  const btn = { minWidth: DSSpace.minTouch, minHeight: DSSpace.minTouch, alignItems: "center" as const, justifyContent: "center" as const };

  return (
    <View style={{ alignItems: "center", marginBottom: DSSpace.s3 }}>
      <View {...pan.panHandlers}>
        <Animated.View key={design} entering={reduce ? undefined : FadeIn.duration(180)}>
          <ClusterView design={design} model={model} width={width} />
        </Animated.View>
      </View>
      {!model.hasData && (
        <Text style={{ color: colors.contentSecondary, fontSize: 13, marginTop: DSSpace.s2 }}>{t("driveMode.noVehicle")}</Text>
      )}
      <View style={{ width, flexDirection: "row", alignItems: "center", justifyContent: "space-between", marginTop: DSSpace.s1 }}>
        <PressableScale accessibilityRole="button" accessibilityLabel={t("cluster.prev")} onPress={() => step(-1)} style={btn}>
          <MaterialCommunityIcons name="chevron-left" size={26} color={colors.contentPrimary} />
        </PressableScale>
        <PressableScale
          accessibilityRole="button"
          accessibilityHint={t("cluster.pickerHint")}
          onPress={() => setPickerOpen(true)}
          style={[btn, { flexDirection: "row", gap: 4, flex: 1 }]}
        >
          <Text style={{ color: colors.contentPrimary, fontWeight: "600", fontSize: 15 }}>{t(nameKey(design))}</Text>
          <MaterialCommunityIcons name="chevron-down" size={18} color={colors.contentSecondary} />
        </PressableScale>
        <PressableScale accessibilityRole="button" accessibilityLabel={t("cluster.next")} onPress={() => step(1)} style={btn}>
          <MaterialCommunityIcons name="chevron-right" size={26} color={colors.contentPrimary} />
        </PressableScale>
      </View>
      <View style={{ flexDirection: "row", gap: 6 }}>
        {CLUSTER_DESIGNS.map((id) => (
          <View key={id} style={{ width: 6, height: 6, borderRadius: 3, backgroundColor: id === design ? colors.accent : colors.hairline }} />
        ))}
      </View>
      <ClusterPickerSheet visible={pickerOpen} selected={design} onSelect={setDesign} onClose={() => setPickerOpen(false)} />
    </View>
  );
}
