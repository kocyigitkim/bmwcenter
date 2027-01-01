import React from "react";
import { Circle, RoundedRect } from "@shopify/react-native-skia";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { DIAL, DialText, Needle, Nums, Ticks, TrackArc, ValueArc, polar, useAnimatedFraction, zoneColor } from "../dialKit";

const A0 = -130;
const A1 = 130;

function Dial({ cx, cy, r, frac, labels, red, big, unit, dim }: {
  cx: number; cy: number; r: number; frac: number; labels: string[]; red: number; big: string; unit: string; dim: boolean;
}) {
  const angle = useAnimatedFraction(A0 + (A1 - A0) * frac);
  return (
    <>
      <Circle cx={cx} cy={cy} r={r} color={DIAL.FACE2} />
      <Circle cx={cx} cy={cy} r={r} color={DIAL.RIM} style="stroke" strokeWidth={2} />
      <Ticks cx={cx} cy={cy} r1={r - 4} r2={r - 8} a0={A0} a1={A1} n={(labels.length - 1) * 4} color={DIAL.TICK} w={1} />
      <Ticks cx={cx} cy={cy} r1={r - 4} r2={r - 12} a0={A0} a1={A1} n={labels.length - 1} color={DIAL.TEXT} w={2} />
      {red > 0 && <TrackArc cx={cx} cy={cy} r={r - 6} a0={A0 + (A1 - A0) * red} a1={A1} color={DIAL.RED} width={4} />}
      <Nums cx={cx} cy={cy} r={r - 22} a0={A0} a1={A1} labels={labels} size={9} color={DIAL.TEXT} />
      <DialText x={cx} y={cy + r * 0.5} text={big} size={15} color={DIAL.TEXT} weight="700" />
      <DialText x={cx} y={cy + r * 0.5 + 12} text={unit} size={8} color={DIAL.MUTE} />
      <Needle cx={cx} cy={cy} len={r - 14} angle={angle} color={DIAL.RED} dim={dim} />
    </>
  );
}

function Half({ cx, cy, frac, color, label, val }: { cx: number; cy: number; frac: number; color: string; label: string; val: string }) {
  const f = useAnimatedFraction(frac);
  return (
    <>
      <TrackArc cx={cx} cy={cy} r={40} a0={-90} a1={90} color={DIAL.TRACK} width={8} cap="round" />
      <ValueArc cx={cx} cy={cy} r={40} a0={-90} a1={90} frac={f} color={color} width={8} cap="round" />
      <DialText x={cx} y={cy - 12} text={val} size={18} color={DIAL.TEXT} weight="700" />
      <DialText x={cx} y={cy + 6} text={label} size={9} color={DIAL.MUTE} />
    </>
  );
}

export function KlasikDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  return (
    <>
      <Dial cx={78} cy={112} r={68} frac={m.speed.frac} labels={m.speed.labels} red={0} big={m.speed.text} unit={m.speed.unit} dim={m.speed.value == null} />
      <Dial cx={222} cy={112} r={68} frac={m.rpm.frac} labels={m.rpm.labels} red={m.rpm.redFrac} big={m.rpm.kText} unit={t("cluster.label.rpmScale")} dim={m.rpm.value == null} />
      <Half cx={78} cy={262} frac={m.fuel.frac} color={zoneColor(m.fuel.semantic, DIAL.ACC)} label={t("cluster.label.fuel")} val={m.fuel.value == null ? m.fuel.text : "%" + m.fuel.text} />
      <Half cx={222} cy={262} frac={m.coolant.frac} color={zoneColor(m.coolant.semantic, DIAL.GREEN)} label={t("cluster.label.coolant")} val={m.coolant.value == null ? m.coolant.text : m.coolant.text + "°"} />
      <RoundedRect x={20} y={300} width={260} height={56} r={12} color={DIAL.FACE2} />
      <DialText x={36} y={318} text={t("cluster.label.trip")} size={9} color={DIAL.MUTE} anchor="start" />
      <DialText x={36} y={338} text={m.trip.distanceText} size={18} color={DIAL.TEXT} anchor="start" weight="700" />
      <DialText x={264} y={318} text={t("cluster.label.average")} size={9} color={DIAL.MUTE} anchor="end" />
      <DialText x={264} y={338} text={m.trip.avgText} size={18} color={DIAL.TEXT} anchor="end" weight="700" />
    </>
  );
}
