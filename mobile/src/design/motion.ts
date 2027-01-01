import { Easing } from "react-native";

/** Shared timing and navigation transitions for the app. */
export const MOTION = {
  duration: {
    tab: 220,
    screen: 280,
    press: 90,
    arcMount: 900,
    arcUpdate: 300,
    progressMount: 700,
    progressUpdate: 400,
    entrance: 420,
    crossfade: 220,
    breath: 2800,
    sweep: 1600,
    sweepPause: 5200,
    sweepStartDelay: 800,
    flash: 600,
  },
  stagger: 70,
  spring: {
    slide: { damping: 18, stiffness: 180, mass: 0.9 },
    press: { damping: 15, stiffness: 320 },
  },
  easing: Easing.out(Easing.cubic),
} as const;

export function stackTransitionOptions(reduceMotion: boolean) {
  return {
    headerShown: false,
    animation: reduceMotion ? ("none" as const) : ("slide_from_right" as const),
    animationDuration: reduceMotion ? 0 : MOTION.duration.screen,
  };
}

/** Tabs switch without a scene animation: "shift" left a revisited tab invisible once it had been detached. */
export function tabTransitionOptions(_reduceMotion: boolean) {
  return { animation: "none" as const };
}
