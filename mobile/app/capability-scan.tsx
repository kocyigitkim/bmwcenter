import React from "react";
import { Screen, Section, ListRow } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { useOBDStore } from "@/core/obd/obdService";
import { useAppSettings } from "@/core/settings/appSettings";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import { resolveAllCapabilities, type CapabilityState } from "@/core/obd/capabilityResolver";

const STATE_COLOR: Record<CapabilityState, "semNominal" | "semCritical" | "semAttention"> = {
  supported: "semNominal",
  unsupported: "semCritical",
  unknown: "semAttention",
};

const STATE_ICON: Record<CapabilityState, keyof typeof MaterialCommunityIcons.glyphMap> = {
  supported: "check-circle",
  unsupported: "close-circle",
  unknown: "help-circle",
};

export default function CapabilityScanScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const supportedPIDs = useOBDStore((s) => s.supportedPIDs);
  const legacyPlatform = useAppSettings((s) => s.vehiclePlatform);
  const profile = useVehicleProfile();
  const mode22 = useOBDStore((s) => s.mode22);
  // The picker stores a profile id, not a platform, so the profile's pid pack decides.
  const vehiclePlatform = profile.pidPack !== "universal" ? profile.pidPack : legacyPlatform;
  const capabilities = resolveAllCapabilities(supportedPIDs.size > 0, vehiclePlatform, mode22);

  return (
    <Screen back title={t("settings.capabilities")}>
      <Section>
        {capabilities.map((cap) => (
          <ListRow
            key={cap.feature}
            title={t(`capability.${cap.feature}`, { defaultValue: cap.feature })}
            subtitle={cap.detail ? t(cap.detail, { defaultValue: cap.detail, ...cap.detailParams }) : undefined}
            trailing={<MaterialCommunityIcons name={STATE_ICON[cap.state]} size={22} color={colors[STATE_COLOR[cap.state]]} />}
          />
        ))}
      </Section>
    </Screen>
  );
}
