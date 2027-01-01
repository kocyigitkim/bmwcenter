import React from "react";
import { Circle, RoundedRect } from "@shopify/react-native-skia";
import { useDerivedValue } from "react-native-reanimated";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { DIAL, DialText, useAnimatedFraction } from "../dialKit";

export function GeceDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const f = useAnimatedFraction(m.speed.nightFrac);
  const w = useDerivedValue(() => 180 * f.value);
  const warn = m.warnings[0];
  const reading = warn ? { coolant: m.coolant, oil: m.oil, voltage: m.voltage, fuel: m.fuel }[warn.kind] : undefined;
  const border = warn?.semantic === "critical" ? DIAL.RED : DIAL.AMBER;
  return (
    <>
      <DialText x={150} y={150} text={m.speed.text} size={128} color={DIAL.NIGHT} weight="700" opacity={0.92} />
      <DialText x={150} y={226} text={m.speed.unit} size={15} color={DIAL.NIGHT} weight="500" opacity={0.55} />
      <RoundedRect x={60} y={250} width={180} height={3} r={1.5} color={DIAL.NIGHT} opacity={0.15} />
      <RoundedRect x={60} y={250} width={w} height={3} r={1.5} color={DIAL.NIGHT} opacity={0.7} />
      {warn && reading ? (
        <>
          <RoundedRect x={30} y={290} width={240} height={60} r={12} color="#2a1010" />
          <RoundedRect x={30} y={290} width={240} height={60} r={12} color={border} style="stroke" strokeWidth={2} />
          <DialText x={150} y={310} text={t("cluster.night.warn." + warn.kind)} size={10} color={border} />
          <DialText x={150} y={332} text={reading.text + " " + reading.unit} size={22} color={DIAL.TEXT} weight="700" />
          {m.warnings.length > 1 && (
            <DialText x={150} y={366} text={t("cluster.night.more", { count: m.warnings.length - 1 })} size={11} color={DIAL.NIGHT} weight="500" opacity={0.55} />
          )}
        </>
      ) : m.hasData && m.nightMonitored > 0 ? (
        <>
          <Circle cx={96} cy={320} r={3} color={DIAL.NIGHT} opacity={0.45} />
          <DialText x={106} y={320} text={t("cluster.night.allNormal")} size={12} color={DIAL.NIGHT} anchor="start" weight="500" opacity={0.45} />
        </>
      ) : !m.hasData ? (
        <DialText x={150} y={320} text={t("driveMode.noVehicle")} size={12} color={DIAL.NIGHT} weight="500" opacity={0.45} />
      ) : null}
    </>
  );
}
