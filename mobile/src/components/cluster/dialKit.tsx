import React, { useEffect, useMemo } from "react";
import { Platform } from "react-native";
import { Circle, Group, Line, Path, RoundedRect, Skia, Text as SkText, matchFont, type SkFont, type SkPath } from "@shopify/react-native-skia";
import { Easing, useDerivedValue, useReducedMotion, useSharedValue, withTiming, type SharedValue } from "react-native-reanimated";
import type { SemanticColor } from "@/design/tokens";
import { seg7Segments } from "@/core/dashboard/clusterMath";

export const DIAL = {
  FACE: "#0b0f14", FACE2: "#141b24", RIM: "#2a3542", TRACK: "#222c38", TICK: "#6b7888",
  TEXT: "#eef3f8", MUTE: "#8b98a9", ACC: "#38bdf8", BLUE: "#1c6fe0", RED: "#ff4d4d",
  AMBER: "#ffb020", GREEN: "#3ddc97", TEAL: "#4af2c8", NIGHT: "#ffa64d",
};

export function zoneColor(semantic: SemanticColor, identity: string): string {
  return semantic === "critical" ? DIAL.RED : semantic === "attention" ? DIAL.AMBER : semantic === "cold" ? DIAL.BLUE : identity;
}

export const polar = (cx: number, cy: number, r: number, a: number): [number, number] => {
  const t = (a * Math.PI) / 180;
  return [cx + r * Math.sin(t), cy - r * Math.cos(t)];
};

const pathCache = new Map<string, SkPath>();
/** Angles in degrees clockwise from 12 o'clock; Skia's zero is 3 o'clock, hence -90. */
export function arcPath(cx: number, cy: number, r: number, a0: number, a1: number): SkPath {
  const key = `${cx},${cy},${r},${a0},${a1}`;
  let p = pathCache.get(key);
  if (!p) {
    p = Skia.Path.Make();
    p.addArc(Skia.XYWHRect(cx - r, cy - r, 2 * r, 2 * r), a0 - 90, a1 - a0);
    pathCache.set(key, p);
  }
  return p;
}

type Weight = "500" | "600" | "700";
const fontCache = new Map<string, SkFont>();
function getFont(size: number, weight: Weight): SkFont {
  const key = `${size}-${weight}`;
  let f = fontCache.get(key);
  if (!f) {
    f = matchFont({ fontFamily: Platform.select({ ios: "Helvetica Neue", default: "sans-serif" }), fontSize: size, fontWeight: weight });
    fontCache.set(key, f);
  }
  return f;
}

export function DialText({ x, y, text, size, color, anchor = "middle", weight = "600", opacity }: {
  x: number; y: number; text: string; size: number; color: string;
  anchor?: "start" | "middle" | "end"; weight?: Weight; opacity?: number;
}) {
  const font = getFont(size, weight);
  const w = font.measureText(text).width;
  const m = font.getMetrics();
  const dx = anchor === "middle" ? w / 2 : anchor === "end" ? w : 0;
  return <SkText x={x - dx} y={y - (m.ascent + m.descent) / 2} text={text} font={font} color={color} opacity={opacity} />;
}

export function Ticks({ cx, cy, r1, r2, a0, a1, n, color, w }: {
  cx: number; cy: number; r1: number; r2: number; a0: number; a1: number; n: number; color: string; w: number;
}) {
  const path = useMemo(() => {
    const p = Skia.Path.Make();
    for (let i = 0; i <= n; i++) {
      const a = a0 + ((a1 - a0) * i) / n;
      const [x0, y0] = polar(cx, cy, r1, a);
      const [x1, y1] = polar(cx, cy, r2, a);
      p.moveTo(x0, y0);
      p.lineTo(x1, y1);
    }
    return p;
  }, [cx, cy, r1, r2, a0, a1, n]);
  return <Path path={path} style="stroke" strokeWidth={w} color={color} />;
}

export function Nums({ cx, cy, r, a0, a1, labels, size, color }: {
  cx: number; cy: number; r: number; a0: number; a1: number; labels: string[]; size: number; color: string;
}) {
  return (
    <>
      {labels.map((l, i) => {
        const [x, y] = polar(cx, cy, r, a0 + ((a1 - a0) * i) / (labels.length - 1));
        return <DialText key={i} x={x} y={y} text={l} size={size} color={color} />;
      })}
    </>
  );
}

export function useAnimatedFraction(target: number): SharedValue<number> {
  const reduce = useReducedMotion();
  const sv = useSharedValue(target);
  useEffect(() => {
    sv.value = reduce ? target : withTiming(target, { duration: 300, easing: Easing.out(Easing.quad) });
  }, [target, reduce, sv]);
  return sv;
}

export function Needle({ cx, cy, len, angle, color, dim }: {
  cx: number; cy: number; len: number; angle: SharedValue<number>; color: string; dim?: boolean;
}) {
  const transform = useDerivedValue(() => [{ rotate: (angle.value * Math.PI) / 180 }]);
  return (
    <Group opacity={dim ? 0.35 : 1}>
      <Group origin={{ x: cx, y: cy }} transform={transform}>
        <Line p1={{ x: cx, y: cy + 10 }} p2={{ x: cx, y: cy - len }} color={color} style="stroke" strokeWidth={3} strokeCap="round" />
      </Group>
      <Circle cx={cx} cy={cy} r={6} color={DIAL.FACE} />
      <Circle cx={cx} cy={cy} r={6} color={color} style="stroke" strokeWidth={2} />
    </Group>
  );
}

export function ValueArc({ cx, cy, r, a0, a1, frac, color, width, cap = "butt" }: {
  cx: number; cy: number; r: number; a0: number; a1: number; frac: SharedValue<number>;
  color: string; width: number; cap?: "butt" | "round";
}) {
  const opacity = useDerivedValue(() => (frac.value > 0.004 ? 1 : 0));
  return <Path path={arcPath(cx, cy, r, a0, a1)} style="stroke" strokeWidth={width} strokeCap={cap} color={color} start={0} end={frac} opacity={opacity} />;
}

export function TrackArc({ cx, cy, r, a0, a1, color, width, cap = "butt", opacity }: {
  cx: number; cy: number; r: number; a0: number; a1: number; color: string; width: number; cap?: "butt" | "round"; opacity?: number;
}) {
  return <Path path={arcPath(cx, cy, r, a0, a1)} style="stroke" strokeWidth={width} strokeCap={cap} color={color} opacity={opacity} />;
}

export function Bar({ x, y, w, frac, label, valueText, color }: {
  x: number; y: number; w: number; frac: number; label: string; valueText: string; color: string;
}) {
  const f = useAnimatedFraction(Math.min(1, Math.max(0, frac)));
  const width = useDerivedValue(() => w * f.value);
  return (
    <>
      <DialText x={x} y={y - 12} text={label} size={10} color={DIAL.MUTE} anchor="start" />
      <DialText x={x + w} y={y - 12} text={valueText} size={13} color={DIAL.TEXT} anchor="end" weight="700" />
      <RoundedRect x={x} y={y} width={w} height={8} r={4} color={DIAL.TRACK} />
      <RoundedRect x={x} y={y} width={width} height={8} r={4} color={color} />
    </>
  );
}

export function Blocks({ x, y, n, w, h, gap, lit, color }: {
  x: number; y: number; n: number; w: number; h: number; gap: number; lit: number; color: string;
}) {
  return (
    <>
      {Array.from({ length: n }, (_, i) => (
        <RoundedRect key={i} x={x + i * (w + gap)} y={y} width={w} height={h} r={1.5} color={i < lit ? color : DIAL.TRACK} />
      ))}
    </>
  );
}

export function Seg7Digit({ x, y, w, h, ch, color }: { x: number; y: number; w: number; h: number; ch: string; color: string }) {
  const t = 9;
  const on = seg7Segments(ch);
  const g: Record<string, [number, number, number, number]> = {
    a: [x + t, y, w - 2 * t, t], b: [x + w - t, y + t, t, h / 2 - t * 1.5], c: [x + w - t, y + h / 2 + t / 2, t, h / 2 - t * 1.5],
    d: [x + t, y + h - t, w - 2 * t, t], e: [x, y + h / 2 + t / 2, t, h / 2 - t * 1.5], f: [x, y + t, t, h / 2 - t * 1.5],
    g: [x + t, y + h / 2 - t / 2, w - 2 * t, t],
  };
  return (
    <>
      {Object.keys(g).map((k) => (
        <RoundedRect key={k} x={g[k][0]} y={g[k][1]} width={g[k][2]} height={g[k][3]} r={2} color={color} opacity={on.includes(k) ? 1 : 0.08} />
      ))}
    </>
  );
}
