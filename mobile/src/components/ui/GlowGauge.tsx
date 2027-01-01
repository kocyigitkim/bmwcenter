import React from "react";
import { StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useDerivedValue } from "react-native-reanimated";
import {
  BlurMask, Canvas, Circle, Group, Line, LinearGradient, Oval, Path, RadialGradient, SweepGradient, vec,
} from "@shopify/react-native-skia";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, DSGlow, ITALIC_NUM, glowPad, withAlpha } from "@/design/tokens";
import { arcPath, Ticks, DialText } from "@/components/cluster/dialKit";
import type { MetricView } from "@/core/dashboard/dashboardCategories";
import { zoneColor } from "./zoneColor";
import { StaleTint } from "./StaleTint";
import { useIsStale } from "@/core/obd/freshness";
import { useAmbientMotion, useAnimatedFraction, useBreathing } from "./motion";

const A0 = -135;
const A1 = 135;
const CLEAR = "rgba(0,0,0,0)";

export function GlowGauge({ size, metric, delayIndex = 0 }: { size: number; metric: MetricView; delayIndex?: number }) {
  const { t } = useTranslation();
  const stale = useIsStale(metric.hasValue ? metric.fields : undefined);
  const { colors, scheme } = useTheme();
  const strength = DSGlow.strength[scheme];
  const cx = size / 2;
  const cy = size / 2;
  const R = size / 2 - 8;
  const h = size * 0.9;
  const trackR = R - 14;
  const P = glowPad(DSGlow.blurArc);
  const U = glowPad(DSGlow.blurUnder);

  const frac = useAnimatedFraction(metric.hasValue ? metric.frac : 0, { delay: delayIndex * 80 });
  const breath = useBreathing(useAmbientMotion() && metric.hasValue, 0.45, 0.8);
  const underStyle = useAnimatedStyle(() => ({ opacity: breath.value * strength * (metric.hasValue ? 1 : 0.35) }));

  const visible = useDerivedValue(() => (frac.value > 0.004 ? 1 : 0));
  const glowOpacity = useDerivedValue(() => visible.value * 0.85);
  const tipX = useDerivedValue(() => cx + trackR * Math.sin(((A0 + (A1 - A0) * frac.value) * Math.PI) / 180));
  const tipY = useDerivedValue(() => cy - trackR * Math.cos(((A0 + (A1 - A0) * frac.value) * Math.PI) / 180));

  const solid = zoneColor(colors, metric.semantic);
  const tipLine = useDerivedValue(() => {
    const a = ((A0 + (A1 - A0) * frac.value) * Math.PI) / 180;
    return { x: cx + (trackR - 7) * Math.sin(a), y: cy - (trackR - 7) * Math.cos(a) };
  });
  const tipOut = useDerivedValue(() => {
    const a = ((A0 + (A1 - A0) * frac.value) * Math.PI) / 180;
    return { x: cx + (trackR + 7) * Math.sin(a), y: cy - (trackR + 7) * Math.cos(a) };
  });
  const majors = Math.max(1, (metric.scale?.length ?? 9) - 1);
  const path = arcPath(cx, cy, trackR, A0, A1);

  return (
    <View
      style={{ width: size, height: h }}
      accessible
      accessibilityLabel={[t(metric.labelKey), metric.text, metric.unit].filter(Boolean).join(" ")}
    >
      <Animated.View pointerEvents="none" style={[{ position: "absolute", left: -U, top: h - 30 - U, width: size + 2 * U, height: 16 + 2 * U }, underStyle]}>
        <Canvas style={{ width: size + 2 * U, height: 16 + 2 * U }}>
          <Oval x={U + cx - R * 0.75} y={U} width={R * 1.5} height={16} color={colors.accent}>
            <BlurMask blur={DSGlow.blurUnder} style="normal" />
          </Oval>
        </Canvas>
      </Animated.View>

      <Canvas pointerEvents="none" style={{ position: "absolute", left: -P, top: -P, width: size + 2 * P, height: h + 2 * P }}>
        <Group transform={[{ translateX: P }, { translateY: P }]}>
        <Circle cx={cx} cy={cy} r={R}>
          <RadialGradient c={vec(cx, cy - R * 0.35)} r={R * 1.3} colors={[colors.dialFaceHi, colors.dialFace]} />
        </Circle>
        <Circle cx={cx} cy={cy} r={R - 0.75} style="stroke" strokeWidth={1.5}>
          <LinearGradient start={vec(0, cy - R)} end={vec(0, cy + R)} colors={[colors.glassEdgeHi, CLEAR]} />
        </Circle>
        <Circle cx={cx} cy={cy} r={R - 10} style="stroke" strokeWidth={1} color={colors.glassEdge} opacity={0.5} />
        <Path path={path} style="stroke" strokeWidth={9} strokeCap="round" color={withAlpha(colors.canvas, 0.75)} />
        <Path path={arcPath(cx, cy, trackR - 3.5, A0, A1)} style="stroke" strokeWidth={1} strokeCap="round" color={withAlpha(colors.glassEdgeHi, 0.3)} />
        {metric.zones?.map((z, i) => (
          <Path key={i} path={path} style="stroke" strokeWidth={9} start={z.from} end={z.to} color={withAlpha(zoneColor(colors, z.semantic) ?? colors.accent, 0.3)} />
        ))}
        <Path path={path} style="stroke" strokeWidth={13} strokeCap="round" start={0} end={frac} opacity={glowOpacity} color={solid ?? colors.accent}>
          <BlurMask blur={DSGlow.blurArc} style="normal" />
        </Path>
        <Path path={path} style="stroke" strokeWidth={9} strokeCap="round" start={0} end={frac} opacity={visible} color={solid ?? colors.accent}>
          {!solid && <SweepGradient c={vec(cx, cy)} colors={[colors.accentLo, colors.accent, colors.accentHi]} start={135} end={405} />}
        </Path>
        <Ticks cx={cx} cy={cy} r1={R - 22} r2={R - 32} a0={A0} a1={A1} n={majors} color={colors.dialTick} w={2} />
        <Ticks cx={cx} cy={cy} r1={R - 22} r2={R - 27} a0={A0} a1={A1} n={40} color={withAlpha(colors.dialTick, 0.4)} w={1} />
        {metric.scale?.map((l, i) => {
          const a = A0 + ((A1 - A0) * i) / majors;
          const rr = R - 42;
          return (
            <DialText key={i} x={cx + rr * Math.sin((a * Math.PI) / 180)} y={cy - rr * Math.cos((a * Math.PI) / 180)} text={l} size={8.5} color={withAlpha(colors.contentSecondary, 0.8)} />
          );
        })}
        <Line p1={tipLine} p2={tipOut} strokeWidth={2.5} strokeCap="round" color={colors.onAccent} opacity={visible} />
        <Circle cx={tipX} cy={tipY} r={4} color={colors.accentHi} opacity={visible}>
          <BlurMask blur={4} style="normal" />
        </Circle>
        </Group>
      </Canvas>
      <View pointerEvents="none" style={{ position: "absolute", left: cx - R, top: cy - R, width: 2 * R, height: 2 * R }}>
        <StaleTint stale={stale} radius={R} />
      </View>

      <View pointerEvents="none" style={[styles.center, { height: size }]}>
        <Text style={[styles.value, ITALIC_NUM, { color: colors.contentPrimary }]} numberOfLines={1} adjustsFontSizeToFit>
          {metric.text}
        </Text>
        {!!metric.unit && <Text style={[styles.unit, { color: colors.contentSecondary }]}>{metric.unit}</Text>}
        {!!metric.caption && <Text style={[styles.caption, { color: colors.contentSecondary }]}>{metric.caption}</Text>}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  center: { position: "absolute", left: 0, right: 0, top: 0, alignItems: "center", justifyContent: "center", paddingHorizontal: 40 },
  value: { fontSize: DSFont.gaugeValue },
  unit: { fontSize: 13 },
  caption: { fontSize: 12, marginTop: 4 },
});
