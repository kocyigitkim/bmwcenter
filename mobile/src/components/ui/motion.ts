import { useEffect, useRef } from "react";
import { useIsFocused } from "expo-router";
import {
  Easing,
  FadeInDown,
  cancelAnimation,
  useAnimatedStyle,
  useReducedMotion,
  useSharedValue,
  withDelay,
  withRepeat,
  withSpring,
  withTiming,
  type SharedValue,
} from "react-native-reanimated";
import { DSGlow } from "@/design/tokens";
import { MOTION } from "@/design/motion";

/** True while the screen is focused and the user has not asked for reduced motion. */
export function useAmbientMotion(): boolean {
  const focused = useIsFocused();
  const reduce = useReducedMotion();
  return focused && !reduce;
}

export function useBreathing(
  enabled: boolean,
  min: number = DSGlow.haloMin,
  max: number = DSGlow.haloMax,
  period: number = MOTION.duration.breath
): SharedValue<number> {
  const sv = useSharedValue(max * 0.8);
  useEffect(() => {
    if (enabled) {
      sv.value = min;
      sv.value = withRepeat(withTiming(max, { duration: period / 2, easing: Easing.inOut(Easing.sin) }), -1, true);
    } else {
      cancelAnimation(sv);
      sv.value = max * 0.8;
    }
    return () => cancelAnimation(sv);
  }, [enabled, min, max, period, sv]);
  return sv;
}

export function usePressScale(to = 0.96) {
  const reduce = useReducedMotion();
  const scale = useSharedValue(1);
  const pressed = useSharedValue(0);
  const animatedStyle = useAnimatedStyle(() => ({
    transform: [{ scale: scale.value }],
    opacity: reduce && pressed.value ? 0.85 : 1,
  }));
  return {
    animatedStyle,
    onPressIn: () => {
      pressed.value = 1;
      if (!reduce) scale.value = withTiming(to, { duration: MOTION.duration.press });
    },
    onPressOut: () => {
      pressed.value = 0;
      if (!reduce) scale.value = withSpring(1, MOTION.spring.press);
    },
  };
}

export function useAnimatedFraction(
  target: number,
  { delay = 0, durations }: { delay?: number; durations?: { mount: number; update: number } } = {}
): SharedValue<number> {
  const reduce = useReducedMotion();
  const sv = useSharedValue(0);
  const first = useRef(true);
  useEffect(() => {
    if (reduce) {
      sv.value = target;
    } else if (first.current) {
      sv.value = withDelay(delay, withTiming(target, { duration: durations?.mount ?? MOTION.duration.arcMount, easing: Easing.out(Easing.cubic) }));
    } else {
      sv.value = withTiming(target, { duration: durations?.update ?? MOTION.duration.arcUpdate, easing: Easing.out(Easing.quad) });
    }
    first.current = false;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [target, reduce, sv]);
  return sv;
}

/** Sets `sv` to 1 on every change of `trigger` after the first, then eases back to `base` (0 for a pure flash). */
export function useFlash(trigger: unknown, sv: SharedValue<number>, base: number): void {
  const reduce = useReducedMotion();
  const first = useRef(true);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    if (reduce) return;
    sv.value = 1;
    sv.value = withTiming(base, { duration: MOTION.duration.flash, easing: Easing.out(Easing.cubic) });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [trigger]);
}

export function entering(index: number, reduce: boolean) {
  return reduce
    ? undefined
    : FadeInDown.delay(index * MOTION.stagger).duration(MOTION.duration.entrance).easing(Easing.out(Easing.cubic));
}
