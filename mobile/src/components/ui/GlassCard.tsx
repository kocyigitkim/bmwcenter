import React, { useMemo, useState } from "react";
import { StyleSheet, View, type LayoutChangeEvent, type StyleProp, type ViewStyle } from "react-native";
import {
  BlurMask, Canvas, Circle, DashPathEffect, Group, LinearGradient, Path, RadialGradient, RoundedRect, Skia, rect, rrect, vec,
} from "@shopify/react-native-skia";
import { useTheme } from "@/design/theme";
import { DSGlow, glowPad, DSRadius, DSSpace, withAlpha } from "@/design/tokens";
import Animated, { useAnimatedStyle } from "react-native-reanimated";
import { PressableScale } from "./PressableScale";
import { StaleTint } from "./StaleTint";
import { useAmbientMotion, useBreathing } from "./motion";

interface Props {
  children?: React.ReactNode;
  style?: StyleProp<ViewStyle>;
  padding?: number;
  glow?: boolean;
  glowColor?: string;
  breathe?: boolean;
  decoration?: "none" | "wave" | "road";
  onPress?: () => void;
  accessibilityLabel?: string;
  /** Defined = the card tints orange while true (value not read for over 10 s). */
  stale?: boolean;
}

const R = DSRadius.glass;
const CLEAR = "rgba(0,0,0,0)";

export function GlassCard({ children, style, padding = DSSpace.cardPadding, glow, glowColor, breathe, decoration = "none", onPress, accessibilityLabel, stale }: Props) {
  const { colors, scheme } = useTheme();
  const [size, setSize] = useState({ w: 0, h: 0 });
  const strength = DSGlow.strength[scheme];
  const gc = glowColor ?? colors.accent;
  const ambient = useAmbientMotion();
  const breath = useBreathing(!!breathe && ambient, 0.55, 1);
  const glowStyle = useAnimatedStyle(() => ({ opacity: breathe ? breath.value : 1 }));
  const onLayout = (e: LayoutChangeEvent) => {
    const { width, height } = e.nativeEvent.layout;
    setSize((p) => (p.w === width && p.h === height ? p : { w: width, h: height }));
  };
  const { w, h } = size;
  const pad = glow ? glowPad(DSGlow.blurCard) : 0;

  const wavePaths = useMemo(() => {
    if (decoration !== "wave" || !w) return [];
    return [0, 1, 2].map((k) => {
      const p = Skia.Path.Make();
      p.moveTo(w * 0.45, h * 0.95 - 6 * k);
      p.cubicTo(w * 0.65, h * 0.55 - 6 * k, w * 0.8, h * 1.05 - 6 * k, w, h * 0.5 - 8 * k);
      return p;
    });
  }, [decoration, w, h]);
  const roadPath = useMemo(() => {
    if (decoration !== "road" || !w) return undefined;
    const p = Skia.Path.Make();
    p.moveTo(w * 0.55, h);
    p.lineTo(w * 0.93, h * 0.15);
    p.moveTo(w * 0.98, h);
    p.lineTo(w * 0.93, h * 0.15);
    return p;
  }, [decoration, w, h]);
  const centerPath = useMemo(() => {
    if (decoration !== "road" || !w) return undefined;
    const p = Skia.Path.Make();
    p.moveTo(w * 0.765, h);
    p.lineTo(w * 0.93, h * 0.15);
    return p;
  }, [decoration, w, h]);

  const body = (
    <View
      onLayout={onLayout}
      style={[{ borderRadius: R, backgroundColor: colors.glassBottom, padding }, style]}
    >
      {w > 0 && glow && (
        <Animated.View pointerEvents="none" style={[{ position: "absolute", left: -pad, top: -pad, width: w + 2 * pad, height: h + 2 * pad }, glowStyle]}>
          <Canvas style={{ width: w + 2 * pad, height: h + 2 * pad }}>
            <Group transform={[{ translateX: pad }, { translateY: pad }]}>
              <RoundedRect x={0} y={0} width={w} height={h} r={R} style="stroke" strokeWidth={2}>
                <LinearGradient start={vec(0, h)} end={vec(w, 0)} colors={[withAlpha(gc, 0.9 * strength), CLEAR]} />
                <BlurMask blur={DSGlow.blurCard} style="normal" />
              </RoundedRect>
              <RoundedRect x={0} y={0} width={w} height={h} r={R} style="stroke" strokeWidth={1}>
                <LinearGradient start={vec(0, h)} end={vec(w, 0)} colors={[withAlpha(gc, 0.8), CLEAR]} />
              </RoundedRect>
            </Group>
          </Canvas>
        </Animated.View>
      )}
      {w > 0 && (
        <Canvas pointerEvents="none" style={{ position: "absolute", left: 0, top: 0, width: w, height: h }}>
          <Group>
            <RoundedRect x={0} y={0} width={w} height={h} r={R}>
              <LinearGradient start={vec(0, 0)} end={vec(0, h)} colors={[colors.glassTop, colors.glassBottom]} />
            </RoundedRect>
            <RoundedRect x={0.5} y={0.5} width={w - 1} height={h - 1} r={R} style="stroke" strokeWidth={1}>
              <LinearGradient start={vec(0, 0)} end={vec(0, h)} colors={[colors.glassEdgeHi, colors.glassEdge]} />
            </RoundedRect>
            <Group clip={rrect(rect(0, 0, w, h), R, R)}>
              {wavePaths.map((p, k) => (
                <Path
                  key={k}
                  path={p}
                  style="stroke"
                  strokeWidth={1}
                  color={k === 0 && glow ? withAlpha(gc, 0.25 * strength) : withAlpha(colors.decor, 0.05 + 0.02 * k)}
                />
              ))}
              {roadPath && <Path path={roadPath} style="stroke" strokeWidth={1} color={withAlpha(colors.decor, 0.08)} />}
              {centerPath && (
                <Path path={centerPath} style="stroke" strokeWidth={1} color={withAlpha(colors.decor, 0.12)}>
                  <DashPathEffect intervals={[10, 8]} />
                </Path>
              )}
              {decoration === "road" && (
                <Circle cx={w * 0.93} cy={h * 0.8} r={42}>
                  <RadialGradient c={vec(w * 0.93, h * 0.8)} r={42} colors={[withAlpha(colors.accent, 0.55 * strength), CLEAR]} />
                </Circle>
              )}
            </Group>
          </Group>
        </Canvas>
      )}
      {stale !== undefined && <StaleTint stale={stale} radius={R} />}
      {children}
    </View>
  );

  if (!onPress) return body;
  return (
    <PressableScale onPress={onPress} accessibilityRole="button" accessibilityLabel={accessibilityLabel} style={styles.press}>
      {body}
    </PressableScale>
  );
}

const styles = StyleSheet.create({ press: { alignSelf: "stretch" } });
