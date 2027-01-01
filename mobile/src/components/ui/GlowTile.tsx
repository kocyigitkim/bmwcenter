import React from "react";
import { StyleSheet, View } from "react-native";
import Animated, { useAnimatedStyle, type SharedValue } from "react-native-reanimated";
import { BlurMask, Canvas, Line, LinearGradient, RoundedRect, vec } from "@shopify/react-native-skia";
import { useTheme } from "@/design/theme";
import { DSGlow, glowPad, withAlpha } from "@/design/tokens";

/** Active-tab tile: a halo that only animates opacity (compositor) over a static fill. */
export function GlowTile({ width, height, radius, halo }: { width: number; height: number; radius: number; halo: SharedValue<number> }) {
  const { colors, scheme } = useTheme();
  const strength = DSGlow.strength[scheme];
  const haloStyle = useAnimatedStyle(() => ({ opacity: halo.value * strength }));
  const pad = glowPad(DSGlow.blurTile);
  return (
    <View pointerEvents="none" style={{ width, height }}>
      <Animated.View style={[{ position: "absolute", left: -pad, top: -pad }, haloStyle]}>
        <Canvas style={{ width: width + 2 * pad, height: height + 2 * pad }}>
          <RoundedRect x={pad} y={pad} width={width} height={height} r={radius} color={colors.accent}>
            <BlurMask blur={DSGlow.blurTile} style="normal" />
          </RoundedRect>
        </Canvas>
      </Animated.View>
      <Canvas style={StyleSheet.absoluteFill}>
        <RoundedRect x={0.6} y={0.6} width={width - 1.2} height={height - 1.2} r={radius}>
          <LinearGradient start={vec(0, 0)} end={vec(0, height)} colors={[withAlpha(colors.accentHi, 0.42), withAlpha(colors.accentLo, 0.18)]} />
        </RoundedRect>
        <RoundedRect x={0.6} y={0.6} width={width - 1.2} height={height - 1.2} r={radius} style="stroke" strokeWidth={1.2} color={withAlpha(colors.accent, 0.9)} />
        <Line p1={vec(radius, 1.5)} p2={vec(width - radius, 1.5)} strokeWidth={1} color={withAlpha(colors.glassEdgeHi, 0.35)} />
      </Canvas>
    </View>
  );
}
