import React from "react";
import { StyleSheet } from "react-native";
import { Canvas, LinearGradient, Rect, vec } from "@shopify/react-native-skia";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTheme } from "@/design/theme";
import { DSScrim, withAlpha } from "@/design/tokens";

/** Smooth ease-out ramp so the scrim edge never reads as a line. */
const POS = [0, 0.25, 0.5, 0.75, 1];
const ALPHA = [1, 0.85, 0.55, 0.2, 0];

/** Fixed gradient from the canvas colour to transparent. `solid` px are fully opaque, then it fades over `fade` px. */
export function EdgeScrim({ edge, solid, fade }: { edge: "top" | "bottom"; solid: number; fade: number }) {
  const { colors } = useTheme();
  const total = solid + fade;
  const a = edge === "top" ? vec(0, solid) : vec(0, fade);
  const b = edge === "top" ? vec(0, total) : vec(0, 0);
  return (
    <Canvas pointerEvents="none" style={[styles.base, edge === "top" ? { top: 0 } : { bottom: 0 }, { height: total }]}>
      <Rect x={0} y={0} width={4000} height={total}>
        <LinearGradient start={a} end={b} positions={POS} colors={ALPHA.map((k) => withAlpha(colors.canvas, k))} />
      </Rect>
    </Canvas>
  );
}

/** Keeps scrolled content from running under the clock and the Dynamic Island. */
export function TopScrim() {
  const insets = useSafeAreaInsets();
  return <EdgeScrim edge="top" solid={insets.top} fade={DSScrim.topFade} />;
}

const styles = StyleSheet.create({ base: { position: "absolute", left: 0, right: 0 } });
