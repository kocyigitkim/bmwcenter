import React from "react";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { DIAL, Bar, DialText, Nums, Ticks, TrackArc, ValueArc, useAnimatedFraction, zoneColor } from "../dialKit";

export function MerkezDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const cx = 150, cy = 148, a0 = -135, a1 = 135;
  const f = useAnimatedFraction(m.rpm.frac);
  const colorRed = m.rpm.frac > m.rpm.redFrac;
  return (
    <>
      <TrackArc cx={cx} cy={cy} r={108} a0={a0} a1={a1} color={DIAL.TRACK} width={12} cap="round" />
      <ValueArc cx={cx} cy={cy} r={108} a0={a0} a1={a1} frac={f} color={colorRed ? DIAL.RED : DIAL.ACC} width={12} cap="round" />
      <TrackArc cx={cx} cy={cy} r={122} a0={a0 + 270 * m.rpm.redFrac} a1={a1} color={DIAL.RED} width={3} />
      <Ticks cx={cx} cy={cy} r1={96} r2={90} a0={a0} a1={a1} n={m.rpm.labels.length - 1} color={DIAL.TICK} w={2} />
      <Nums cx={cx} cy={cy} r={78} a0={a0} a1={a1} labels={m.rpm.labels} size={12} color={DIAL.MUTE} />
      <DialText x={cx} y={cy - 6} text={m.speed.text} size={76} color={DIAL.TEXT} weight="700" />
      <DialText x={cx} y={cy + 40} text={m.speed.unit} size={14} color={DIAL.MUTE} />
      <DialText x={cx} y={cy + 96} text={t("cluster.label.rpmScale")} size={9} color={DIAL.MUTE} />
      <Bar x={24} y={318} w={114} frac={m.fuel.frac} color={zoneColor(m.fuel.semantic, DIAL.ACC)} label={t("cluster.label.fuel")} valueText={m.fuel.value == null ? m.fuel.text : "%" + m.fuel.text} />
      <Bar x={162} y={318} w={114} frac={m.coolant.frac} color={zoneColor(m.coolant.semantic, DIAL.GREEN)} label={t("cluster.label.coolant")} valueText={m.coolant.value == null ? m.coolant.text : m.coolant.text + "°C"} />
      <DialText x={150} y={356} text={t("cluster.merkez.footer", { distance: m.trip.distanceText, avg: m.trip.avgText })} size={11} color={DIAL.MUTE} />
    </>
  );
}
