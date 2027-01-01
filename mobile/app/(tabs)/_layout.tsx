import React from "react";
import { useEffect, useRef } from "react";
import { Tabs, useRouter, usePathname } from "expo-router";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { useReducedMotion } from "react-native-reanimated";
import { tabTransitionOptions } from "@/design/motion";
import { View } from "react-native";
import { FloatingTabBar } from "@/components/ui/FloatingTabBar";
import { TopScrim } from "@/components/ui/EdgeScrim";
import { AmbientBackground } from "@/components/ui/AmbientBackground";
import { useTripRecorder } from "@/core/trip/tripRecorder";
import { useAppSettings } from "@/core/settings/appSettings";
import { shouldAutoOpenDriveMode } from "@/core/trip/driveMode";

export default function TabsLayout() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const reduceMotion = useReducedMotion();
  const router = useRouter();
  const pathname = usePathname();
  const tripKind = useTripRecorder((s) => s.state.kind);
  const autoOpen = useAppSettings((s) => s.driveModeAutoOpen);
  const prevKind = useRef(tripKind);

  useEffect(() => {
    if (shouldAutoOpenDriveMode(prevKind.current, tripKind, autoOpen) && pathname !== "/drive-mode") {
      router.push("/drive-mode");
    }
    prevKind.current = tripKind;
  }, [tripKind]);

  return (
    <View style={{ flex: 1, backgroundColor: colors.canvas }}>
    <AmbientBackground />
    <Tabs
      tabBar={(props) => <FloatingTabBar {...props} />}
      screenOptions={{
        ...tabTransitionOptions(reduceMotion),
        headerShown: false,
        sceneStyle: { backgroundColor: "transparent" },
      }}
    >
      <Tabs.Screen
        name="index"
        options={{
          title: t("tab.dashboard"),
          tabBarIcon: ({ focused, color, size }) => (
            <MaterialCommunityIcons name={focused ? "view-dashboard" : "view-dashboard-outline"} color={color} size={size} />
          ),
        }}
      />
      <Tabs.Screen
        name="fuel"
        options={{
          title: t("tab.fuel"),
          tabBarIcon: ({ focused, color, size }) => (
            <MaterialCommunityIcons name={focused ? "gas-station" : "gas-station-outline"} color={color} size={size} />
          ),
        }}
      />
      <Tabs.Screen
        name="trips"
        options={{
          title: t("tab.trips"),
          tabBarIcon: ({ focused, color, size }) => (
            <MaterialCommunityIcons name={focused ? "map" : "map-outline"} color={color} size={size} />
          ),
        }}
      />
      <Tabs.Screen
        name="insights"
        options={{
          title: t("tab.insights"),
          tabBarIcon: ({ focused, color, size }) => (
            <MaterialCommunityIcons name={focused ? "chart-box" : "chart-box-outline"} color={color} size={size} />
          ),
        }}
      />
      <Tabs.Screen
        name="settings"
        options={{
          title: t("tab.settings"),
          tabBarIcon: ({ focused, color, size }) => (
            <MaterialCommunityIcons name={focused ? "cog" : "cog-outline"} color={color} size={size} />
          ),
        }}
      />
    </Tabs>
    <TopScrim />
    </View>
  );
}
