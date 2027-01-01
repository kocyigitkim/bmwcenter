import React from "react";
import { View } from "react-native";
import { Canvas, Group } from "@shopify/react-native-skia";
import { useTranslation } from "react-i18next";
import { DSRadius } from "@/design/tokens";
import { nameKey, type ClusterDesignId } from "@/core/dashboard/clusterDesign";
import type { ClusterModel } from "./useClusterModel";
import { DIAL } from "./dialKit";
import { KlasikDial } from "./designs/KlasikDial";
import { MerkezDial } from "./designs/MerkezDial";
import { PistDial } from "./designs/PistDial";
import { YayDial } from "./designs/YayDial";
import { RetroDial } from "./designs/RetroDial";
import { GeceDial } from "./designs/GeceDial";
import { VerimDial } from "./designs/VerimDial";
import { UcluDial } from "./designs/UcluDial";

const DIALS: Record<ClusterDesignId, React.ComponentType<{ m: ClusterModel }>> = {
  klasik: KlasikDial, merkez: MerkezDial, pist: PistDial, yay: YayDial,
  retro: RetroDial, gece: GeceDial, verim: VerimDial, uclu: UcluDial,
};

export function ClusterView({ design, model, width }: { design: ClusterDesignId; model: ClusterModel; width: number }) {
  const { t } = useTranslation();
  const Dial = DIALS[design];
  return (
    <View
      accessibilityRole="image"
      accessibilityLabel={t("cluster.a11y", { name: t(nameKey(design)), speed: model.speed.text + " " + model.speed.unit })}
      style={{ width, backgroundColor: DIAL.FACE, borderRadius: DSRadius.card, borderWidth: 1, borderColor: DIAL.RIM, overflow: "hidden" }}
    >
      <Canvas style={{ width: width - 2, height: ((width - 2) * 380) / 300 }}>
        <Group transform={[{ scale: (width - 2) / 300 }]}>
          <Dial m={model} />
        </Group>
      </Canvas>
    </View>
  );
}
