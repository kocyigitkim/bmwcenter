import React from "react";
import { Circle, RoundedRect } from "@shopify/react-native-skia";
import { useDerivedValue } from "react-native-reanimated";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { consumptionFrac } from "@/core/dashboard/clusterMath";
import { DIAL, DialText, TrackArc, ValueArc, polar, useAnimatedFraction } from "../dialKit";

const CX = 150, CY = 142, R = 104, A0 = -135;
const ZONES: [number, number, string][] = [[-135, -25, DIAL.GREEN], [-25, 65, DIAL.ACC], [65, 135, DIAL.AMBER]];

export function VerimDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const load = useAnimatedFraction(m.load.frac ?? 0);
  const aL = useDerivedValue(() => A0 + 270 * load.value);
  const mx = useDerivedValue(() => CX + R * Math.sin((aL.value * Math.PI) / 180));
  const my = useDerivedValue(() => CY - R * Math.cos((aL.value * Math.PI) / 180));
  const [ex, ey] = polar(CX, CY, R - 26, -85);
  const [gx, gy] = polar(CX, CY, R - 26, 100);
  const inst = m.cons.instL100;
  const avg = m.cons.avgL100;
  const cf = useAnimatedFraction(inst != null ? consumptionFrac(inst) : 0);
  const cw = useDerivedValue(() => 252 * cf.value);
  const barColor = avg == null ? DIAL.ACC : inst != null && inst > avg ? DIAL.AMBER : DIAL.GREEN;
  return (
    <>
      {ZONES.map(([z0, z1, c]) => (
        <ZoneArc key={z0} z0={z0 + 1} z1={z1 - 1} color={c} aL={aL} />
      ))}
      {m.load.frac != null && <Circle cx={mx} cy={my} r={10} color={DIAL.FACE} />}
      {m.load.frac != null && <Circle cx={mx} cy={my} r={10} color={DIAL.TEXT} style="stroke" strokeWidth={3} />}
      <DialText x={ex} y={ey} text={t("cluster.label.eco")} size={11} color={DIAL.GREEN} weight="700" />
      <DialText x={gx} y={gy} text={t("cluster.label.power")} size={11} color={DIAL.AMBER} weight="700" />
      <DialText x={CX} y={CY - 6} text={m.speed.text} size={70} color={DIAL.TEXT} weight="700" />
      <DialText x={CX} y={CY + 36} text={m.speed.unit} size={14} color={DIAL.MUTE} />
      <DialText x={24} y={284} text={t("cluster.label.instant")} size={9} color={DIAL.MUTE} anchor="start" />
      <DialText x={24} y={308} text={m.cons.instText} size={30} color={DIAL.TEXT} anchor="start" weight="700" />
      <DialText x={84} y={312} text={m.cons.instUnit} size={11} color={DIAL.MUTE} anchor="start" />
      <DialText x={276} y={284} text={t("cluster.label.average")} size={9} color={DIAL.MUTE} anchor="end" />
      <DialText x={276} y={308} text={m.cons.avgText} size={22} color={DIAL.TEXT} anchor="end" weight="700" />
      <RoundedRect x={24} y={338} width={252} height={8} r={4} color={DIAL.TRACK} />
      <RoundedRect x={24} y={338} width={cw} height={8} r={4} color={barColor} />
      {avg != null && <RoundedRect x={24 + (252 * consumptionFrac(avg)) - 1} y={332} width={2} height={20} r={0} color={DIAL.TEXT} />}
    </>
  );
}

function ZoneArc({ z0, z1, color, aL }: { z0: number; z1: number; color: string; aL: { value: number } }) {
  const frac = useDerivedValue(() => Math.min(1, Math.max(0, (aL.value - z0) / (z1 - z0))));
  return (
    <>
      <TrackArc cx={CX} cy={CY} r={R} a0={z0} a1={z1} color={color} width={14} opacity={0.22} />
      <ValueArc cx={CX} cy={CY} r={R} a0={z0} a1={z1} frac={frac} color={color} width={14} />
    </>
  );
}
