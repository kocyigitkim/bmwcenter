import React from "react";
import { Circle, RoundedRect } from "@shopify/react-native-skia";
import { useDerivedValue } from "react-native-reanimated";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { DIAL, Bar, DialText, TrackArc, ValueArc, useAnimatedFraction, zoneColor } from "../dialKit";

function Pod({ cx, frac, color, val, label }: { cx: number; frac: number; color: string; val: string; label: string }) {
  const f = useAnimatedFraction(frac);
  return (
    <>
      <Circle cx={cx} cy={62} r={42} color={DIAL.FACE2} />
      <Circle cx={cx} cy={62} r={42} color={DIAL.RIM} style="stroke" strokeWidth={1.5} />
      <TrackArc cx={cx} cy={62} r={33} a0={-130} a1={130} color={DIAL.TRACK} width={6} cap="round" />
      <ValueArc cx={cx} cy={62} r={33} a0={-130} a1={130} frac={f} color={color} width={6} cap="round" />
      <DialText x={cx} y={60} text={val} size={17} color={DIAL.TEXT} weight="700" />
      <DialText x={cx} y={80} text={label} size={8} color={DIAL.MUTE} />
    </>
  );
}

export function UcluDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const f = useAnimatedFraction(m.rpm.frac);
  const w = useDerivedValue(() => 252 * f.value);
  const rf = m.rpm.redFrac;
  return (
    <>
      <Pod cx={56} frac={m.boost.frac} color={DIAL.ACC} val={m.boost.text} label={`${t("cluster.label.boost")} ${m.boost.unit}`} />
      <Pod cx={150} frac={m.oil.frac} color={m.oil.semantic === "critical" ? DIAL.RED : DIAL.GREEN} val={m.oil.value == null ? m.oil.text : m.oil.text + "°"} label={t("cluster.label.oil")} />
      <Pod cx={244} frac={m.voltage.frac} color={m.voltage.semantic === "critical" ? DIAL.RED : DIAL.AMBER} val={m.voltage.text} label={`${t("cluster.label.battery")} ${m.voltage.unit}`} />
      <DialText x={150} y={192} text={m.speed.text} size={100} color={DIAL.TEXT} weight="700" />
      <DialText x={150} y={248} text={m.speed.unit} size={14} color={DIAL.MUTE} />
      <RoundedRect x={24} y={272} width={252} height={10} r={5} color={DIAL.TRACK} />
      <RoundedRect x={24 + 252 * rf} y={272} width={252 * (1 - rf)} height={10} r={5} color="#4a1c1c" />
      <RoundedRect x={24} y={272} width={w} height={10} r={5} color={m.rpm.frac > rf ? DIAL.RED : DIAL.ACC} />
      <DialText x={24} y={294} text={t("cluster.label.rpm")} size={9} color={DIAL.MUTE} anchor="start" />
      <DialText x={276} y={294} text={m.rpm.value == null ? m.rpm.fullText : `${m.rpm.fullText} ${t("unit.rpm")}`} size={11} color={DIAL.TEXT} anchor="end" />
      <Bar x={24} y={340} w={114} frac={m.fuel.frac} color={zoneColor(m.fuel.semantic, DIAL.ACC)} label={t("cluster.label.fuel")} valueText={m.fuel.value == null ? m.fuel.text : "%" + m.fuel.text} />
      <Bar x={162} y={340} w={114} frac={m.coolant.frac} color={zoneColor(m.coolant.semantic, DIAL.GREEN)} label={t("cluster.label.coolant")} valueText={m.coolant.value == null ? m.coolant.text : m.coolant.text + "°C"} />
    </>
  );
}
