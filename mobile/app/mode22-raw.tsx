import React, { useCallback } from "react";
import { useFocusEffect } from "expo-router";
import { useTranslation } from "react-i18next";
import { Screen, Section, ListRow, Hint, PrimaryButton } from "@/components/ui";
import { useOBDStore } from "@/core/obd/obdService";
import { useMode22Store } from "@/core/obd/mode22Store";
import { isSimulated } from "@/core/session/scope";
import { mode22Defs, mode22Platform, mode22Request, headerOf, DYNAMIC_FALLBACK_ENABLED, MODE22_GROUPS, type Mode22Def } from "@/core/obd/mode22";
import { useAppSettings } from "@/core/settings/appSettings";
import { useVehicleProfile } from "@/core/vehicle/useVehicleProfile";
import { useLiveClock } from "@/hooks/useLiveClock";

const hex = (b: number) => b.toString(16).toUpperCase().padStart(2, "0");

export default function Mode22RawScreen() {
  const { t } = useTranslation();
  const profile = useVehicleProfile();
  const legacyPlatform = useAppSettings((s) => s.vehiclePlatform);
  const connected = useOBDStore((s) => s.connection.status === "connected");
  const { results, status, lastError, dynamicRefused, stats } = useMode22Store();
  const now = useLiveClock(1000);

  // While this screen is open every DID is polled; leaving it returns to the normal tiers.
  useFocusEffect(
    useCallback(() => {
      useMode22Store.getState().setForceAll(true);
      return () => useMode22Store.getState().setForceAll(false);
    }, [])
  );

  const platform = mode22Platform({ simulated: isSimulated(), pidPack: profile.pidPack, vehiclePlatform: legacyPlatform });
  const defs = mode22Defs(platform);

  const age = (at?: number) => {
    if (at == null) return t("mode22Raw.never");
    const s = Math.max(0, Math.round((now - at) / 1000));
    return s < 60 ? t("mode22Raw.agoSec", { n: s }) : t("mode22Raw.agoMin", { n: Math.floor(s / 60) });
  };

  const row = (d: Mode22Def) => {
    const r = results[d.id];
    const header = r?.header ?? (status.addressing ? headerOf(status.addressing) : "7DF");
    const state = !r
      ? t("mode22Raw.state.waiting")
      : r.state === "negative"
        ? t("mode22Raw.state.negative", { nrc: hex(r.nrc ?? 0) })
        : t(`mode22Raw.state.${r.state}`);
    const bytes = r?.raw;
    const rawLine = bytes
      ? `${bytes.length ? bytes.map(hex).join(" ") : "-"}  A=${bytes[0] ?? "-"}${bytes.length > 1 ? `  A*256+B=${bytes[0]! * 256 + bytes[1]!}` : ""}`
      : "-";
    const value = r?.value != null ? `${Math.round(r.value * 100) / 100} ${d.unit}` : "-";
    return (
      <ListRow
        key={d.id}
        title={`${t(d.nameKey)}  ·  ${mode22Request(d.did).replace(/^22/, "22 ")}`}
        value={value}
        subtitle={[
          `${t("mode22Raw.header")}: ${header}   ${t("mode22Raw.state")}: ${state}`,
          `${t("mode22Raw.method")}: ${r?.method ? t(`mode22Raw.method.${r.method}`) : "-"}`,
          `${t("mode22Raw.raw")}: ${rawLine}`,
          `${t("mode22Raw.formula")}: ${d.formula}`,
          `${t("mode22Raw.lastOk")}: ${age(r?.okAt)}`,
        ].join("\n")}
      />
    );
  };

  return (
    <Screen back title={t("mode22Raw.title")}>
      {defs.length === 0 ? (
        <Section>
          <Hint>{t("mode22Raw.noProfile")}</Hint>
        </Section>
      ) : (
        <>
          {!connected && (
            <Section>
              <Hint>{t("mode22Raw.notConnected")}</Hint>
              <PrimaryButton label={t("connection.connect")} onPress={() => useOBDStore.getState().autoConnect()} />
            </Section>
          )}
          <Section>
            <ListRow
              title={t("mode22Raw.session")}
              subtitle={[
                status.addressing ? t("mode22Raw.addressing", { mode: t(`mode22Raw.addr.${status.addressing}`) }) : t("mode22Raw.noAddressing"),
                stats ? t("mode22Raw.speed", { batching: t(`mode22Raw.batching.${stats.batching}`), ms: stats.msPerRequest ?? "-", full: stats.fullRefreshMs != null ? Math.round(stats.fullRefreshMs / 100) / 10 : "-" }) : "",
                lastError ? t("mode22Raw.lastError", { text: lastError }) : "",
                !DYNAMIC_FALLBACK_ENABLED ? t("mode22Raw.dynamicOff") : dynamicRefused ? t("mode22Raw.dynamicNrc", { nrc: dynamicRefused }) : "",
              ].filter(Boolean).join("\n")}
            />
          </Section>
          {MODE22_GROUPS.map((g) => (
            <Section key={g} title={t(`mode22Raw.group.${g}`)}>
              {g === "experimental" && <Hint>{t("mode22Raw.experimentalHint")}</Hint>}
              {defs.filter((d) => d.group === g).map(row)}
            </Section>
          ))}
        </>
      )}
    </Screen>
  );
}
