import React from "react";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { litRevSegments, litSegments, segmentIsRed } from "@/core/dashboard/clusterMath";
import { DIAL, Blocks, DialText, Nums, TrackArc, zoneColor } from "../dialKit";

export function YayDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const cx = 150, cy = 196, r = 122, a0 = -118, a1 = 118, n = 30, step = (a1 - a0) / n;
  const lit = m.rpm.value == null ? 0 : litRevSegments(m.rpm.frac, n);
  const accFrom = Math.round(n * (m.rpm.redFrac - 0.2));
  return (
    <>
      {Array.from({ length: n }, (_, i) => (
        <TrackArc key={i} cx={cx} cy={cy} r={r} a0={a0 + i * step + 1} a1={a0 + (i + 1) * step - 1} width={22}
          color={i < lit ? (segmentIsRed(i, n, m.rpm.redFrac) ? DIAL.RED : i >= accFrom ? DIAL.ACC : DIAL.BLUE) : DIAL.TRACK} />
      ))}
      <Nums cx={cx} cy={cy} r={94} a0={a0} a1={a1} labels={m.rpm.labels} size={11} color={DIAL.MUTE} />
      <DialText x={cx} y={cy - 8} text={m.speed.text} size={84} color={DIAL.TEXT} weight="700" />
      <DialText x={cx} y={cy + 40} text={m.speed.unit} size={14} color={DIAL.MUTE} />
      <DialText x={24} y={318} text={t("cluster.label.fuel")} size={10} color={DIAL.MUTE} anchor="start" />
      <DialText x={138} y={318} text={m.fuel.value == null ? m.fuel.text : "%" + m.fuel.text} size={13} color={DIAL.TEXT} anchor="end" weight="700" />
      <Blocks x={24} y={330} n={10} w={9.6} h={12} gap={2} lit={litSegments(m.fuel.frac, 10)} color={DIAL.ACC} />
      <DialText x={162} y={318} text={t("cluster.label.coolant")} size={10} color={DIAL.MUTE} anchor="start" />
      <DialText x={276} y={318} text={m.coolant.value == null ? m.coolant.text : m.coolant.text + m.coolant.unit} size={13} color={DIAL.TEXT} anchor="end" weight="700" />
      <Blocks x={162} y={330} n={10} w={9.6} h={12} gap={2} lit={litSegments(m.coolant.frac, 10)} color={zoneColor(m.coolant.semantic, DIAL.GREEN)} />
    </>
  );
}
