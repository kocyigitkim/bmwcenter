import React, { useEffect, useRef, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useDerivedValue, useReducedMotion, useSharedValue, withSpring } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSFont, DSRadius, withAlpha } from "@/design/tokens";
import { MOTION } from "@/design/motion";
import { GlowTile } from "./GlowTile";
import { PressableScale } from "./PressableScale";
import { useBreathing, useFlash } from "./motion";

type MCIName = keyof typeof MaterialCommunityIcons.glyphMap;
const PAD = 4;

export function SegmentedCategoryBar({ items, value, onChange, breathing, accessibilityLabel }: {
  items: { key: string; label: string; icon: MCIName }[];
  value: string;
  onChange: (k: string) => void;
  breathing: boolean;
  accessibilityLabel?: string;
}) {
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  const [width, setWidth] = useState(0);
  const itemW = width > 0 ? (width - 2 * PAD) / items.length : 0;
  const index = Math.max(0, items.findIndex((i) => i.key === value));

  const tx = useSharedValue(0);
  const placed = useRef(false);
  useEffect(() => {
    if (itemW === 0) return;
    const target = index * itemW;
    tx.value = reduce || !placed.current ? target : withSpring(target, MOTION.spring.slide);
    placed.current = true;
  }, [index, itemW, reduce, tx]);
  const tileStyle = useAnimatedStyle(() => ({ transform: [{ translateX: tx.value }] }));

  const breath = useBreathing(breathing);
  const flash = useSharedValue(0);
  useFlash(value, flash, 0);
  const halo = useDerivedValue(() => Math.max(breath.value, flash.value));

  return (
    <View
      accessibilityRole="tablist"
      accessibilityLabel={accessibilityLabel}
      onLayout={(e) => setWidth(e.nativeEvent.layout.width)}
      style={[styles.bar, { backgroundColor: colors.glassBottom, borderColor: colors.glassEdge, borderTopColor: colors.glassEdgeHi }]}
    >
      {itemW > 0 && (
        <>
          <Animated.View pointerEvents="none" style={[styles.tile, tileStyle]}>
            <GlowTile width={itemW} height={56} radius={DSRadius.segmentTile} halo={halo} />
          </Animated.View>
          {items.slice(1).map((it, i) => (
            <View
              key={it.key}
              pointerEvents="none"
              style={[styles.divider, { left: PAD + (i + 1) * itemW, backgroundColor: withAlpha(colors.contentPrimary, 0.08), opacity: i === index || i + 1 === index ? 0 : 1 }]}
            />
          ))}
        </>
      )}
      <View style={styles.items}>
        {items.map((it) => {
          const active = it.key === value;
          return (
            <PressableScale
              key={it.key}
              accessibilityRole="tab"
              accessibilityState={{ selected: active }}
              accessibilityLabel={it.label}
              onPress={() => onChange(it.key)}
              style={styles.item}
            >
              <MaterialCommunityIcons name={it.icon} size={20} color={active ? colors.accent : colors.contentSecondary} />
              <Text
                numberOfLines={1}
                adjustsFontSizeToFit
                minimumFontScale={0.8}
                style={[styles.label, { width: itemW - 8, textAlign: "center", color: active ? colors.contentPrimary : colors.contentSecondary, fontWeight: active ? "700" : "500" }]}
              >
                {it.label}
              </Text>
            </PressableScale>
          );
        })}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  bar: { height: 64, padding: PAD, borderRadius: DSRadius.segment, borderWidth: StyleSheet.hairlineWidth },
  tile: { position: "absolute", top: PAD, left: PAD },
  items: { flex: 1, flexDirection: "row" },
  item: { flex: 1, alignItems: "center", justifyContent: "center", gap: 2 },
  label: { fontSize: DSFont.segmentLabel },
  divider: { position: "absolute", top: 18, width: 1, height: 28 },
});
