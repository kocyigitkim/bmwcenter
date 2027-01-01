import React, { useEffect } from "react";
import { Group, Paint, RoundedRect, Shadow } from "@shopify/react-native-skia";
import { useDerivedValue, useReducedMotion, useSharedValue, withRepeat, withTiming } from "react-native-reanimated";
import { useTranslation } from "react-i18next";
import type { ClusterModel } from "../useClusterModel";
import { litRevSegments, litSegments, segmentIsRed, seg7Text } from "@/core/dashboard/clusterMath";
import { DIAL, DialText, Seg7Digit } from "../dialKit";

function Row({ y, label, lit, warn, color, redFrom }: { y: number; label: string; lit: number; warn: boolean; color: string; redFrom?: number }) {
  const reduce = useReducedMotion();
  const o = useSharedValue(1);
  useEffect(() => {
    o.value = 1;
    if (warn && !reduce) o.value = withRepeat(withTiming(0.3, { duration: 500 }), -1, true);
  }, [warn, reduce, o]);
  const opacity = useDerivedValue(() => o.value);
  const c = warn ? DIAL.AMBER : color;
  return (
    <Group opacity={opacity}>
      <DialText x={24} y={y + 8} text={label} size={10} color={c} anchor="start" />
      {Array.from({ length: 12 }, (_, i) => (
        <RoundedRect key={i} x={76 + i * 16.8} y={y} width={13} height={16} r={1} color={warn ? DIAL.AMBER : redFrom != null && i >= redFrom ? DIAL.AMBER : color} opacity={i < lit ? 1 : 0.1} />
      ))}
    </Group>
  );
}

export function RetroDial({ m }: { m: ClusterModel }) {
  const { t } = useTranslation();
  const str = seg7Text(m.speed.value);
  const rev = m.rpm.value == null ? 0 : litRevSegments(m.rpm.frac, 24);
  const bad = (s: string) => s === "attention" || s === "critical";
  const n = m.rpm.labels.length - 1;
  return (
    <>
      <RoundedRect x={10} y={10} width={280} height={360} r={10} color={DIAL.TEAL} style="stroke" strokeWidth={1} opacity={0.35} />
      <Group layer={<Paint><Shadow dx={0} dy={0} blur={3} color="rgba(74,242,200,0.55)" /></Paint>}>
        {[0, 1, 2].map((i) => (
          <Seg7Digit key={i} x={58 + i * 62} y={32} w={50} h={92} ch={str[i]} color={DIAL.TEAL} />
        ))}
        <DialText x={266} y={112} text={m.speed.unit} size={12} color={DIAL.TEAL} anchor="end" />
        {Array.from({ length: 24 }, (_, i) => {
          const h = 14 + i * 3;
          return <RoundedRect key={i} x={24 + i * 10.6} y={248 - h} width={7.6} height={h} r={1} color={segmentIsRed(i, 24, m.rpm.redFrac) ? DIAL.AMBER : DIAL.TEAL} opacity={i < rev ? 1 : 0.1} />;
        })}
        {m.rpm.labels.map((l, i) => (
          <DialText key={i} x={26 + i * (245 / n)} y={262} text={l} size={10} color={DIAL.TEAL} />
        ))}
        <DialText x={276} y={150} text={t("cluster.label.rpmRetro")} size={9} color={DIAL.TEAL} anchor="end" />
        <Row y={288} label={t("cluster.label.fuel")} lit={litSegments(m.fuel.frac, 12)} warn={bad(m.fuel.semantic)} color={DIAL.TEAL} />
        <Row y={326} label={t("cluster.label.temp")} lit={litSegments(m.coolant.frac, 12)} warn={bad(m.coolant.semantic)} color={DIAL.TEAL} redFrom={10} />
      </Group>
    </>
  );
}
