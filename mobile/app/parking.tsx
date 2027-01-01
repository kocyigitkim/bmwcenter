import React from "react";
import { Text, Linking } from "react-native";
import { Screen, GlassCard, PrimaryButton, SecondaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import * as Location from "expo-location";
import { useTheme } from "@/design/theme";
import { DSSpace } from "@/design/tokens";
import { useAppSettings } from "@/core/settings/appSettings";

export default function ParkingScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const settings = useAppSettings();
  const hasLocation = settings.lastParkingLatitude != null && settings.lastParkingLongitude != null;

  const saveLocation = async () => {
    const { status } = await Location.requestForegroundPermissionsAsync();
    if (status !== "granted") return;
    const pos = await Location.getCurrentPositionAsync({});
    settings.set("lastParkingLatitude", pos.coords.latitude);
    settings.set("lastParkingLongitude", pos.coords.longitude);
    const places = await Location.reverseGeocodeAsync(pos.coords).catch(() => []);
    settings.set("lastParkingPlaceName", places[0]?.street ?? places[0]?.name ?? null);
  };

  const openDirections = () => {
    if (!hasLocation) return;
    const url = `https://maps.google.com/?daddr=${settings.lastParkingLatitude},${settings.lastParkingLongitude}&dirflg=w`;
    Linking.openURL(url);
  };

  return (
    <Screen back title={t("parking.title")}>
      <GlassCard glow={hasLocation} style={{ alignItems: "center" }}>
        <MaterialCommunityIcons name="map-marker" size={32} color={colors.accent} />
        <Text style={{ color: colors.contentPrimary, marginTop: DSSpace.s2, fontWeight: "600" }}>
          {hasLocation ? settings.lastParkingPlaceName ?? t("parking.title") : t("dashboard.parkingEmpty")}
        </Text>
      </GlassCard>
      <PrimaryButton icon="map-marker-plus" label={t("parking.save")} onPress={saveLocation} />
      {hasLocation && <SecondaryButton icon="directions" label={t("parking.directions")} onPress={openDirections} />}
    </Screen>
  );
}
