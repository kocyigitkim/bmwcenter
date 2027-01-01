import React from "react";
import { Circle, RoundedRect } from "@shopify/react-native-skia";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { litRevSegments, segmentIsRed, shiftLightsLit } from "@/core/dashboard/clusterMath";
import { DIAL, DialText, zoneColor } from "../dialKit";

export function PistDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const lit = m.rpm.value == null ? 0 : shiftLightsLit(m.rpm.frac);
  const segs = m.rpm.value == null ? 0 : litRevSegments(m.rpm.frac, 28);
  const n = m.rpm.labels.length - 1;
  const cell = (x: number, y: number, label: string, r: { text: string; value?: number; semantic: ClusterModel["oil"]["semantic"] }, unit: string) => (
    <>
      <RoundedRect x={x} y={y} width={124} height={56} r={10} color={DIAL.FACE2} />
      <DialText x={x + 12} y={y + 16} text={label} size={9} color={DIAL.MUTE} anchor="start" />
      <DialText x={x + 12} y={y + 38} text={r.value == null ? r.text : r.text + unit} size={22} color={r.value == null ? DIAL.MUTE : zoneColor(r.semantic, DIAL.TEXT)} anchor="start" weight="700" />
    </>
  );
  return (
    <>
      {Array.from({ length: 12 }, (_, i) => (
        <Circle key={i} cx={24 + i * 22.9} cy={24} r={8} color={i < lit ? (i < 5 ? DIAL.GREEN : i < 9 ? DIAL.AMBER : DIAL.RED) : DIAL.TRACK} />
      ))}
      {Array.from({ length: 28 }, (_, i) => (
        <RoundedRect key={i} x={20 + i * 9.3} y={48} width={7.3} height={30} r={1.5} color={i < segs ? (segmentIsRed(i, 28, m.rpm.redFrac) ? DIAL.RED : DIAL.ACC) : DIAL.TRACK} />
      ))}
      {m.rpm.labels.map((l, i) => (
        <DialText key={i} x={20 + i * (260.4 / n)} y={90} text={l} size={10} color={DIAL.MUTE} />
      ))}
      <DialText x={150} y={160} text={m.speed.text} size={100} color={DIAL.TEXT} weight="700" />
      <DialText x={150} y={216} text={m.speed.unit} size={14} color={DIAL.MUTE} />
      {cell(20, 240, t("cluster.label.coolant"), m.coolant, " " + m.coolant.unit)}
      {cell(156, 240, t("cluster.label.oil"), m.oil, " " + m.oil.unit)}
      {cell(20, 306, t("cluster.label.boost"), m.boost, " " + m.boost.unit)}
      {cell(156, 306, t("cluster.label.battery"), m.voltage, " " + m.voltage.unit)}
    </>
  );
}
