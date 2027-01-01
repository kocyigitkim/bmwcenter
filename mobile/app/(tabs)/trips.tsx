import React, { useCallback, useState } from "react";
import { useTabBarSpace } from "@/components/ui/FloatingTabBar";
import { View, Text, FlatList, StyleSheet } from "react-native";
import Animated, { useReducedMotion } from "react-native-reanimated";
import { GlassCard, ScreenHeader, EmptyState, TopScrim, entering } from "@/components/ui";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTranslation } from "react-i18next";
import { useFocusEffect, useRouter } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { Formatters } from "@/design/formatters";
import { useAppSettings } from "@/core/settings/appSettings";
import { tripRepository } from "@/core/storage/tripRepository";
import { useTripRecorder } from "@/core/trip/tripRecorder";
import type { Trip } from "@/core/storage/models";

export default function TripsScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const insets = useSafeAreaInsets();
  const tabSpace = useTabBarSpace();
  const settings = useAppSettings();
  const router = useRouter();
  const reduce = useReducedMotion();
  const [trips, setTrips] = useState<Trip[]>([]);
  const recorderState = useTripRecorder((s) => s.state);
  const live = useTripRecorder((s) => s.live);

  const activeTripId =
    recorderState.kind === "recording" || recorderState.kind === "paused" ? recorderState.id : undefined;

  useFocusEffect(
    useCallback(() => {
      tripRepository.recentTrips(100).then(setTrips);
    }, [])
  );

  return (
    <View style={{ flex: 1 }}>
      <FlatList
        data={trips}
        keyExtractor={(item) => item.id}
        ListHeaderComponent={<ScreenHeader title={t("trips.title")} />}
        contentContainerStyle={{ padding: DSSpace.screenEdge, paddingTop: insets.top + DSSpace.s3, paddingBottom: tabSpace, gap: DSSpace.cardGap }}
        ListEmptyComponent={<EmptyState icon="map-marker-path" title={t("trips.empty")} />}
        renderItem={({ item, index }) => {
          // The open trip's persisted aggregates lag behind by up to one persist tick,
          // so render the recorder's live values for it instead.
          const isActive = item.id === activeTripId;
          const distanceKm = isActive ? live.distanceKm : item.distanceKm;
          const avgL100 = isActive ? live.avgL100 : item.avgL100 || undefined;

          return (
            <Animated.View entering={index < 8 ? entering(index, reduce) : undefined}>
              <GlassCard glow={isActive} glowColor={isActive ? colors.semNominal : undefined} padding={14} onPress={() => router.push(`/trip/${item.id}`)} accessibilityLabel={new Date(item.startedAt).toLocaleString()}>
                <View style={styles.row}>
                  <MaterialCommunityIcons
                    name={isActive ? "record-circle" : "map-marker-path"}
                    size={22}
                    color={isActive ? colors.semNominal : colors.accent}
                  />
                  <View style={{ flex: 1 }}>
                    <Text style={{ color: colors.contentPrimary, fontWeight: "700" }}>
                      {new Date(item.startedAt).toLocaleString()}
                    </Text>
                    <Text style={{ color: colors.contentSecondary, fontSize: 12 }}>
                      {isActive ? `${t("trip.live.inProgress")} · ` : ""}
                      {Formatters.distance(distanceKm, settings)} · {Formatters.consumption(avgL100, settings)}
                    </Text>
                  </View>
                  <MaterialCommunityIcons name="chevron-right" size={20} color={colors.contentTertiary} />
                </View>
              </GlassCard>
            </Animated.View>
          );
        }}
      />
      <TopScrim />
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3 },
});
