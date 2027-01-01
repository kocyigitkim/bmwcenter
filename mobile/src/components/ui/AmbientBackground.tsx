import React, { useEffect, useMemo } from "react";
import { StyleSheet, View, useWindowDimensions } from "react-native";
import { useDerivedValue, useFrameCallback, useSharedValue } from "react-native-reanimated";
import { Canvas, LinearGradient, Rect, Shader, Skia, vec } from "@shopify/react-native-skia";
import { useTheme } from "@/design/theme";
import { DSAurora, rgbFloats, withAlpha } from "@/design/tokens";
import { useAmbientMotion } from "./motion";

/**
 * One full-screen fragment shader: a slow aurora of warm light (domain-warped sine fields) concentrated at the top
 * and the lower right, a faint perspective grid that only shows where the light is, and an occasional soft sweep.
 */
const SKSL = `
uniform float2 res;
uniform float t;
uniform float sweep;
uniform float strength;
uniform float peak;
uniform float gridPeak;
uniform float sweepPeak;
uniform float3 base;
uniform float3 accent;

float line(float v, float w) {
  float d = abs(fract(v) - 0.5);
  return smoothstep(0.5 - w, 0.5, d);
}

half4 main(float2 xy) {
  float2 uv = xy / res;
  float aspect = res.x / res.y;
  float2 q = float2(uv.x * aspect, uv.y);

  float w = sin(q.x * 1.9 + t * 0.050 + sin(q.y * 2.3 - t * 0.041) * 1.25)
          + 0.55 * sin(q.x * 3.3 - t * 0.067 + q.y * 1.7 + sin(q.x * 1.3 + t * 0.023) * 1.6)
          + 0.35 * sin((q.x + q.y) * 2.6 + t * 0.031 + sin(q.y * 3.1 + t * 0.052) * 1.4);
  float ribbon = pow(clamp(0.5 + 0.5 * w / 1.9, 0.0, 1.0), 2.2);

  float top = 1.0 - smoothstep(0.0, 0.75, uv.y);
  float corner = 0.85 * (1.0 - smoothstep(0.0, 0.75, distance(uv, float2(1.0, 0.95))));
  float region = max(top, corner);
  float light = (0.18 + 0.82 * ribbon) * region;

  // Perspective grid: columns converge towards a vanishing point above the screen, rows bunch up near it.
  float depth = uv.y + 0.35;
  float gx = (uv.x - 0.5) / depth * 5.0;
  float gy = 0.45 / depth + t * 0.012;
  float grid = max(line(gx, 0.07), line(gy * 4.0, 0.07));
  float gridLight = grid * light * light * gridPeak;

  float2 dir = normalize(float2(0.8, 0.6));
  float pos = mix(-0.9, 0.9, sweep);
  float bd = (dot(uv - 0.5, dir) - pos) / 0.18;
  float band = exp(-bd * bd) * step(sweep, 1.0) * step(0.0, sweep);
  float sw = band * sweepPeak * (0.35 + 0.65 * region);

  float lum = (light * peak + gridLight * peak + sw) * strength;
  float3 rgb = base + accent * lum;
  float n = fract(sin(dot(xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
  rgb += n / 255.0;
  return half4(half3(rgb), 1.0);
}
`;

const effect = Skia.RuntimeEffect.Make(SKSL);

/** Animated aurora behind the tabs. Runs at a capped rate, pauses when unfocused or under reduced motion. */
export function AmbientBackground() {
  const { colors, scheme } = useTheme();
  const { width: W, height: H } = useWindowDimensions();
  const running = useAmbientMotion();
  const time = useSharedValue<number>(DSAurora.staticTime);
  const acc = useSharedValue(0);
  const w = Math.ceil(W / DSAurora.divisor);
  const h = Math.ceil(H / DSAurora.divisor);

  const frame = useFrameCallback((info) => {
    "worklet";
    acc.value += info.timeSincePreviousFrame ?? 0;
    if (acc.value < 1000 / DSAurora.fps) return;
    time.value += (acc.value / 1000) * DSAurora.speed;
    acc.value = 0;
  }, false);
  useEffect(() => {
    frame.setActive(running);
  }, [running, frame]);

  const base = useMemo(() => rgbFloats(colors.canvas), [colors.canvas]);
  const accent = useMemo(() => rgbFloats(colors.accent), [colors.accent]);
  const strength = DSAurora.strength[scheme];
  const uniforms = useDerivedValue(() => {
    const secs = (time.value - DSAurora.staticTime) / DSAurora.speed;
    const cyc = secs % DSAurora.sweepEvery;
    const sweep = !running || cyc > DSAurora.sweepTravel ? -1 : cyc / DSAurora.sweepTravel;
    return {
      res: [w, h], t: time.value, sweep, strength, peak: DSAurora.peak, gridPeak: DSAurora.grid, sweepPeak: DSAurora.sweepPeak, base, accent,
    };
  });

  return (
    <View pointerEvents="none" style={StyleSheet.absoluteFill}>
      {effect ? (
        <Canvas
          style={{ position: "absolute", left: 0, top: 0, width: w, height: h, transformOrigin: "top left", transform: [{ scale: DSAurora.divisor }] }}
        >
          <Rect x={0} y={0} width={w} height={h}>
            <Shader source={effect} uniforms={uniforms} />
          </Rect>
        </Canvas>
      ) : (
        <Canvas style={StyleSheet.absoluteFill}>
          <Rect x={0} y={0} width={W} height={H * 0.5}>
            <LinearGradient start={vec(0, 0)} end={vec(0, H * 0.5)} colors={[withAlpha(colors.accent, 0.1 * strength), withAlpha(colors.accent, 0)]} />
          </Rect>
        </Canvas>
      )}
    </View>
  );
}
