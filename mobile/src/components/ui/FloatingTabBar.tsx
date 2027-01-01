import React, { useEffect, useRef, useState } from "react";
import { View, Text, StyleSheet } from "react-native";
import type { BottomTabBarProps } from "expo-router/js-tabs";
import Animated, {
  useAnimatedStyle,
  useDerivedValue,
  useReducedMotion,
  useSharedValue,
  withSpring,
} from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTheme } from "@/design/theme";
import { DSSpace, DSFont, DSGlow, DSScrim } from "@/design/tokens";
import { MOTION } from "@/design/motion";
import { Canvas, LinearGradient, RoundedRect, vec } from "@shopify/react-native-skia";
import { EdgeScrim } from "./EdgeScrim";
import { GlowTile } from "./GlowTile";
import { PressableScale } from "./PressableScale";
import { useFlash } from "./motion";

const BAR_HEIGHT = 68;

/** Space the floating bar occupies at the bottom of a tab screen: bar, its paddings and the safe-area inset. */
export function useTabBarSpace(): number {
  const insets = useSafeAreaInsets();
  return BAR_HEIGHT + DSSpace.s3 + Math.max(insets.bottom, DSSpace.s3) + DSSpace.s2;
}

/** Floating, rounded tab bar that sits in the normal layout flow below the screen. */
export function FloatingTabBar({ state, descriptors, navigation, insets }: BottomTabBarProps) {
  const { colors } = useTheme();
  const reduceMotion = useReducedMotion();
  const [barWidth, setBarWidth] = useState(0);
  const itemWidth = state.routes.length > 0 ? (barWidth - 12) / state.routes.length : 0;

  const translateX = useSharedValue(0);
  const hasPositioned = useRef(false);

  useEffect(() => {
    if (itemWidth === 0) return;
    const target = state.index * itemWidth;
    if (reduceMotion || !hasPositioned.current) {
      translateX.value = target;
      hasPositioned.current = true;
    } else {
      translateX.value = withSpring(target, MOTION.spring.slide);
    }
  }, [state.index, itemWidth, reduceMotion, translateX]);

  const indicatorStyle = useAnimatedStyle(() => ({ transform: [{ translateX: translateX.value }] }));

  const flash = useSharedValue(0);
  useFlash(state.index, flash, 0);
  const halo = useDerivedValue(() => Math.max(DSGlow.haloMin, flash.value));

  return (
    <View
      pointerEvents="box-none"
      style={[styles.outer, { paddingBottom: Math.max(insets.bottom, DSSpace.s3) }]}
    >
      {/* Opaque from the bar's vertical middle down, fading out above it, so content never shows around the bar. */}
      <EdgeScrim edge="bottom" solid={Math.max(insets.bottom, DSSpace.s3) + BAR_HEIGHT / 2} fade={DSScrim.bottomFade + BAR_HEIGHT / 2} />
      <View
        accessibilityRole="tablist"
        onLayout={(e) => setBarWidth(e.nativeEvent.layout.width)}
        style={[styles.bar, { backgroundColor: colors.canvas, borderColor: colors.glassEdge, borderTopColor: colors.glassEdgeHi }]}
      >
        {barWidth > 0 && (
          <Canvas pointerEvents="none" style={StyleSheet.absoluteFill}>
            <RoundedRect x={0} y={0} width={barWidth} height={BAR_HEIGHT} r={24}>
              <LinearGradient start={vec(0, 0)} end={vec(0, BAR_HEIGHT)} colors={[colors.glassTop, colors.glassBottom]} />
            </RoundedRect>
          </Canvas>
        )}
        {itemWidth > 0 && (
          <Animated.View pointerEvents="none" style={[styles.indicator, indicatorStyle]}>
            <GlowTile width={itemWidth} height={56} radius={18} halo={halo} />
          </Animated.View>
        )}
        {state.routes.map((route, index) => {
          const { options } = descriptors[route.key];
          const isFocused = state.index === index;
          const color = isFocused ? colors.accent : colors.contentSecondary;
          const label =
            typeof options.tabBarLabel === "string" ? options.tabBarLabel : options.title ?? route.name;

          const onPress = () => {
            const event = navigation.emit({ type: "tabPress", target: route.key, canPreventDefault: true });
            if (!isFocused && !event.defaultPrevented) {
              navigation.navigate(route.name, route.params);
            }
          };
          const onLongPress = () => {
            navigation.emit({ type: "tabLongPress", target: route.key });
          };

          return (
            <PressableScale
              key={route.key}
              accessibilityRole="tab"
              accessibilityState={{ selected: isFocused }}
              accessibilityLabel={options.tabBarAccessibilityLabel ?? label}
              onPress={onPress}
              onLongPress={onLongPress}
              style={styles.item}
            >
              {options.tabBarIcon?.({ focused: isFocused, color, size: 24 })}
              <Text
                numberOfLines={1}
                style={[styles.label, { color: isFocused ? colors.contentPrimary : colors.contentSecondary, fontWeight: isFocused ? "700" : "500" }]}
              >
                {label}
              </Text>
            </PressableScale>
          );
        })}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  outer: {
    position: "absolute",
    left: 0,
    right: 0,
    bottom: 0,
    paddingHorizontal: DSSpace.s4,
    paddingTop: DSSpace.s3,
    zIndex: 1,
  },
  bar: {
    flexDirection: "row",
    height: BAR_HEIGHT,
    padding: 6,
    borderRadius: 24,
    borderWidth: StyleSheet.hairlineWidth,
    shadowColor: "#000",
    shadowOpacity: 0.3,
    shadowRadius: 16,
    shadowOffset: { width: 0, height: 8 },
    elevation: 12,
  },
  indicator: {
    position: "absolute",
    top: 6,
    left: 6,
  },
  item: {
    flex: 1,
    minHeight: DSSpace.minTouch,
    alignItems: "center",
    justifyContent: "center",
  },
  label: {
    fontSize: DSFont.caption,
    marginTop: 2,
  },
});
