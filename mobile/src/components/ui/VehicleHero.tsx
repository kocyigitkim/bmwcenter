import React, { useEffect } from "react";
import { Image, StyleSheet, Text, View, useWindowDimensions } from "react-native";
import {
  Easing, cancelAnimation, useDerivedValue, useSharedValue, withDelay, withRepeat, withSequence, withTiming,
} from "react-native-reanimated";
import { Canvas, Group, Image as SkImage, LinearGradient, Rect, useImage, vec } from "@shopify/react-native-skia";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSFont, DSGlow, DSRadius, DSSpace, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { MOTION } from "@/design/motion";
import { GlowButton } from "./GlowButton";
import { PressableScale } from "./PressableScale";
import { useAmbientMotion } from "./motion";

const HERO_SRC = require("../../../assets/brand/hero-car.png");
/** Edge-fade stops for the photo mask: opacity ramps 0 -> 1 over the first stretch and 1 -> 0 over the last. */
const HERO_FADE = { x: [0, 0.38, 0.9, 1], y: [0, 0.3, 0.7, 1] };
const HERO_ALPHA_X = [0, 1, 1, 0];
const HERO_ALPHA_Y = [0, 1, 1, 0];
const maskColors = (_n: number, alphas: number[]) => alphas.map((a) => `rgba(0,0,0,${a})`);

type Link = "live" | "waiting" | "off";

export function VehicleHero({ title, subtitle, link, deviceName, onTitlePress, onDrivePress }: {
  title: string; subtitle: string; link: Link; deviceName?: string; onTitlePress: () => void; onDrivePress: () => void;
}) {
  const { t } = useTranslation();
  const { colors, scheme } = useTheme();
  const { width: winW } = useWindowDimensions();
  const ambient = useAmbientMotion();
  const dark = scheme === "dark";
  const heroW = winW * (dark ? 0.7 : 0.55);
  const h = (heroW * 250) / 490 + 8;
  const photo = useImage(HERO_SRC);

  const start = -heroW * 0.4;
  const end = heroW * 1.2;
  const sx = useSharedValue(-heroW * 2);
  useEffect(() => {
    if (ambient) {
      sx.value = start;
      sx.value = withDelay(
        MOTION.duration.sweepStartDelay,
        withRepeat(
          withSequence(
            withTiming(end, { duration: MOTION.duration.sweep, easing: Easing.inOut(Easing.sin) }),
            withDelay(MOTION.duration.sweepPause, withTiming(start, { duration: 0 }))
          ),
          -1
        )
      );
    } else {
      cancelAnimation(sx);
      sx.value = -heroW * 2;
    }
    return () => cancelAnimation(sx);
  }, [ambient, start, end, heroW, sx]);
  const sweepTf = useDerivedValue(() => [{ translateX: sx.value }, { skewX: -0.35 }]);

  const linkIcon = link === "live" ? "check-circle" : link === "waiting" ? "progress-clock" : "circle-outline";
  const linkColor = link === "live" ? colors.semNominal : link === "waiting" ? colors.semAttention : colors.contentTertiary;
  const linkText = t(link === "live" ? "dashboard.hero.linkLive" : link === "waiting" ? "dashboard.hero.linkWaiting" : "dashboard.hero.linkOffline");
  const caption = link === "off" ? undefined : [t("dashboard.hero.protocol"), deviceName].filter(Boolean).join(" · ");

  return (
    <View style={{ height: h }}>
      <View
        pointerEvents="none"
        style={[
          { position: "absolute", top: 0, width: heroW, height: h },
          dark ? { right: 0 } : { right: DSSpace.screenEdge, borderRadius: DSRadius.glass, overflow: "hidden" },
        ]}
      >
        {!dark && <Image source={HERO_SRC} resizeMode="cover" style={{ width: heroW, height: h }} />}
        {dark && (
        <Canvas style={{ position: "absolute", left: 0, top: 0, width: heroW, height: h }}>
          {/* The photo is drawn into a layer and multiplied by edge masks (dstIn), so it fades to transparent on every side over any background. */}
          <Group layer>
            {photo && <SkImage image={photo} x={0} y={0} width={heroW} height={h} fit="cover" />}
            <Group transform={sweepTf}>
              <Rect x={0} y={0} width={heroW * 0.35} height={h} blendMode="srcATop">
                <LinearGradient
                  start={vec(0, 0)}
                  end={vec(heroW * 0.35, 0)}
                  colors={["rgba(0,0,0,0)", withAlpha(colors.accentHi, 0.22 * DSGlow.strength[scheme]), "rgba(0,0,0,0)"]}
                />
              </Rect>
            </Group>
            <Rect x={0} y={0} width={heroW} height={h} blendMode="dstIn">
              <LinearGradient start={vec(0, 0)} end={vec(heroW, 0)} positions={HERO_FADE.x} colors={maskColors(HERO_FADE.x.length, HERO_ALPHA_X)} />
            </Rect>
            <Rect x={0} y={0} width={heroW} height={h} blendMode="dstIn">
              <LinearGradient start={vec(0, 0)} end={vec(0, h)} positions={HERO_FADE.y} colors={maskColors(HERO_FADE.y.length, HERO_ALPHA_Y)} />
            </Rect>
          </Group>
        </Canvas>
        )}
      </View>
      <View style={styles.left}>
        <PressableScale accessibilityRole="button" accessibilityHint={t("dashboard.hero.openGarage")} onPress={onTitlePress} style={styles.titleRow}>
          <Text style={[styles.title, ITALIC_NUM, { color: colors.contentPrimary }]} numberOfLines={1} adjustsFontSizeToFit>{title}</Text>
          <MaterialCommunityIcons name="chevron-right" size={22} color={colors.contentSecondary} />
        </PressableScale>
        <Text style={[styles.subtitle, { color: colors.contentSecondary }]} numberOfLines={1}>{subtitle}</Text>
        <View style={styles.linkRow}>
          <MaterialCommunityIcons name={linkIcon} size={20} color={linkColor} />
          <View style={{ flexShrink: 1 }}>
            <Text style={[styles.link, { color: colors.contentPrimary }]} numberOfLines={1}>{linkText}</Text>
            {!!caption && <Text style={[styles.caption, { color: colors.contentTertiary }]} numberOfLines={1}>{caption}</Text>}
          </View>
        </View>
        <GlowButton size="sm" icon="steering" label={t("dashboard.driveButton")} accessibilityLabel={t("driveMode.open")} onPress={onDrivePress} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  left: { zIndex: 1, width: "58%", marginLeft: DSSpace.screenEdge, justifyContent: "center", gap: 4 },
  titleRow: { flexDirection: "row", alignItems: "center", gap: 2 },
  title: { fontSize: DSFont.heroTitle, flexShrink: 1 },
  subtitle: { fontSize: 14 },
  linkRow: { flexDirection: "row", alignItems: "center", gap: 8, marginVertical: 4 },
  link: { fontSize: 12, fontWeight: "600" },
  caption: { fontSize: 11 },
});
