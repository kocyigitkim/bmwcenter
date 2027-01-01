import type { TextStyle } from "react-native";

export const DSSpace = {
  s1: 4,
  s2: 8,
  s3: 12,
  s4: 16,
  s5: 20,
  s6: 24,
  s7: 32,
  s8: 40,
  screenEdge: 20,
  cardPadding: 18,
  cardGap: 12,
  minTouch: 44,
} as const;

export const DSRadius = {
  card: 26,
  tile: 22,
  chip: 999,
  bar: 6,
  glass: 20,
  segment: 18,
  segmentTile: 14,
} as const;

export const DSFont = {
  display: 48,
  metricXL: 34,
  metricL: 26,
  unit: 13,
  title: 17,
  label: 13,
  caption: 11,
  mono: 13,
  wordmark: 22,
  screenTitle: 26,
  heroTitle: 30,
  gaugeValue: 40,
  cardValue: 28,
  cardUnit: 15,
  segmentLabel: 10,
} as const;

/** Padding a canvas needs around a shape blurred with sigma `blur` (the blur reaches about 3 sigma). */
export const glowPad = (blur: number) => Math.ceil(blur * 3);

export const DSGlow = {
  pad: 14,
  blurTile: 10,
  blurArc: 8,
  blurUnder: 16,
  blurCard: 8,
  haloMin: 0.45,
  haloMax: 0.9,
  strength: { dark: 1, light: 0.45 },
} as const;

/** Ambient aurora shader: peak light before strength, time scale, update rate, render-resolution divisor and the light sweep cadence (seconds). */
export const DSAurora = {
  peak: 0.2,
  grid: 0.5,
  sweepPeak: 0.07,
  speed: 0.6,
  fps: 30,
  divisor: 3,
  sweepEvery: 10,
  sweepTravel: 3.6,
  staticTime: 23,
  strength: { dark: 1, light: 0.3 },
} as const;

/** Parses an `rgb(a)(r, g, b)` token into 0..1 floats for shader uniforms. */
export function rgbFloats(rgba: string): [number, number, number] {
  const m = /rgba?\((\d+),\s*(\d+),\s*(\d+)/.exec(rgba);
  return m ? [Number(m[1]) / 255, Number(m[2]) / 255, Number(m[3]) / 255] : [0, 0, 0];
}

/** Scrims: how far (px) content fades out below the status bar and above the tab bar. */
export const DSScrim = { topFade: 26, bottomFade: 64 } as const;

export const ITALIC_NUM: TextStyle = { fontStyle: "italic", fontWeight: "800", fontVariant: ["tabular-nums"] };

export type SemanticColor = "nominal" | "attention" | "critical" | "cold" | "inactive" | "info";

interface Hex {
  light: number;
  dark: number;
}

function toRgba(hex: number, opacity = 1): string {
  const r = (hex >> 16) & 0xff;
  const g = (hex >> 8) & 0xff;
  const b = hex & 0xff;
  return `rgba(${r}, ${g}, ${b}, ${opacity})`;
}

/** Returns a copy of an `rgba(r, g, b, a)` string with a new alpha. */
export function withAlpha(rgba: string, alpha: number): string {
  const match = /rgba?\((\d+),\s*(\d+),\s*(\d+)/.exec(rgba);
  if (!match) return rgba;
  return `rgba(${match[1]}, ${match[2]}, ${match[3]}, ${alpha})`;
}

const raw = {
  canvas: { light: 0xf2f4f7, dark: 0x07090c },
  canvasElevated: { light: 0xffffff, dark: 0x0d1116 },
  surface1: { light: 0xffffff, dark: 0x12171e },
  surface2: { light: 0xeef1f5, dark: 0x1a212a },
  surface3: { light: 0xe2e7ed, dark: 0x232c37 },
  hairline: { light: 0xd7dde5, dark: 0x2b3541 },

  contentPrimary: { light: 0x0b0f14, dark: 0xf4f7fa },
  contentSecondary: { light: 0x5a6473, dark: 0x9ba6b4 },
  contentTertiary: { light: 0x8a929e, dark: 0x66707e },

  semNominal: { light: 0x1e9e58, dark: 0x2fd07b },
  semAttention: { light: 0xc4822a, dark: 0xf2b23e },
  semCritical: { light: 0xd22c2e, dark: 0xff4d4f },
  semCold: { light: 0x2a76be, dark: 0x4fa8f5 },
  semInactive: { light: 0xa7aeb8, dark: 0x4a5462 },
  semInfo: { light: 0x5849c7, dark: 0x7c6cf5 },

  semWarn: { light: 0xa88a00, dark: 0xffd426 },
  accent: { light: 0xd9560a, dark: 0xff7a1a },
  accentHi: { light: 0xf07c2e, dark: 0xffa24d },
  accentLo: { light: 0xa8420a, dark: 0xb8430c },
  onAccent: { light: 0xffffff, dark: 0xffffff },
  glassTop: { light: 0xffffff, dark: 0x171c23 },
  glassBottom: { light: 0xf7f9fb, dark: 0x0d1015 },
  glassEdge: { light: 0xd7dde5, dark: 0x252c35 },
  glassEdgeHi: { light: 0xffffff, dark: 0x3a434f },
  dialFace: { light: 0xffffff, dark: 0x0b0e12 },
  dialFaceHi: { light: 0xeef1f5, dark: 0x1e242c },
  dialTick: { light: 0x3b4450, dark: 0xe8ecf1 },
  decor: { light: 0x8a929e, dark: 0xffffff },
} satisfies Record<string, Hex>;

export const brandPrimary = toRgba(0xd9560a);
export const brandSecondary = toRgba(0x6e4a9e);
export const brandAccent = toRgba(0xff7a1a);

export function colorsFor(scheme: "light" | "dark") {
  const entries = Object.entries(raw).map(([key, value]) => [key, toRgba(scheme === "dark" ? value.dark : value.light)]);
  return Object.fromEntries(entries) as Record<keyof typeof raw, string>;
}

export const semanticColorKey: Record<SemanticColor, keyof typeof raw> = {
  nominal: "semNominal",
  attention: "semAttention",
  critical: "semCritical",
  cold: "semCold",
  inactive: "semInactive",
  info: "semInfo",
};
