import React, { useEffect, useState } from "react";
import { Alert, StyleSheet, Text, TextInput, View } from "react-native";
import { Screen, GlassCard, PrimaryButton, SecondaryButton } from "@/components/ui";
import { useTranslation } from "react-i18next";
import { useTheme } from "@/design/theme";
import { DSRadius, DSSpace } from "@/design/tokens";
import {
  createUserWithEmailAndPassword,
  getAuth,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signOut,
  type User,
} from "@react-native-firebase/auth";
import { syncCloudBackup } from "@/core/cloud/cloudBackup";
import { useGarage } from "@/core/vehicle/useGarage";

type BusyState = "signIn" | "create" | "sync" | undefined;
const firebaseAuth = getAuth();

export default function CloudSyncScreen() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const [user, setUser] = useState<User | null>(firebaseAuth.currentUser);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState<BusyState>();
  const [lastSync, setLastSync] = useState<string>();

  useEffect(() => onAuthStateChanged(firebaseAuth, setUser), []);

  const authenticate = async (mode: "signIn" | "create") => {
    if (busy) return;
    setBusy(mode);
    try {
      if (mode === "create") await createUserWithEmailAndPassword(firebaseAuth, email.trim(), password);
      else await signInWithEmailAndPassword(firebaseAuth, email.trim(), password);
      setPassword("");
    } catch (error) {
      const code = (error as { code?: string })?.code;
      const key = code === "auth/email-already-in-use" ? "cloud.error.emailInUse"
        : code === "auth/invalid-email" ? "cloud.error.invalidEmail"
        : code === "auth/weak-password" ? "cloud.error.weakPassword"
        : code === "auth/invalid-credential" || code === "auth/user-not-found" || code === "auth/wrong-password" ? "cloud.error.invalidCredentials"
        : "cloud.error.generic";
      Alert.alert(t("cloud.errorTitle"), t(key));
    } finally {
      setBusy(undefined);
    }
  };

  const sync = async () => {
    if (!user || busy) return;
    setBusy("sync");
    try {
      const result = await syncCloudBackup(user.uid);
      await useGarage.getState().load();
      setLastSync(new Date().toLocaleString());
      Alert.alert(t("cloud.syncCompleteTitle"), t("cloud.syncCompleteBody", {
        records: result.records,
        restored: result.restored,
      }));
    } catch {
      Alert.alert(t("cloud.errorTitle"), t("cloud.syncFailed"));
    } finally {
      setBusy(undefined);
    }
  };

  return (
    <Screen back title={t("cloud.title")} subtitle={t("cloud.intro")}>
      <GlassCard>
        {user ? (
          <View style={styles.form}>
            <Text style={[styles.label, { color: colors.contentSecondary }]}>{t("cloud.signedInAs")}</Text>
            <Text style={[styles.email, { color: colors.contentPrimary }]}>{user.email ?? user.uid}</Text>
            <Text style={[styles.hint, { color: colors.contentTertiary }]}>{t("cloud.syncHint")}</Text>
            {lastSync ? <Text style={[styles.hint, { color: colors.contentTertiary }]}>{t("cloud.lastSync", { time: lastSync })}</Text> : null}
            <PrimaryButton icon="cloud-sync-outline" label={t("cloud.syncNow")} loading={busy === "sync"} disabled={busy != null} onPress={sync} />
            <SecondaryButton label={t("cloud.signOut")} disabled={busy != null} onPress={() => signOut(firebaseAuth).catch(() => Alert.alert(t("cloud.errorTitle"), t("cloud.error.generic")))} />
          </View>
        ) : (
          <View style={styles.form}>
            <Text style={[styles.hint, { color: colors.contentSecondary }]}>{t("cloud.signInHint")}</Text>
            <TextInput
              value={email}
              onChangeText={setEmail}
              placeholder={t("cloud.email")}
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              keyboardType="email-address"
              autoCapitalize="none"
              autoComplete="email"
              textContentType="emailAddress"
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
            <TextInput
              value={password}
              onChangeText={setPassword}
              placeholder={t("cloud.password")}
              placeholderTextColor={colors.contentTertiary}
              selectionColor={colors.accent}
              secureTextEntry
              autoCapitalize="none"
              autoComplete="password"
              textContentType="password"
              style={[styles.input, { color: colors.contentPrimary, borderColor: colors.glassEdge, backgroundColor: colors.surface2 }]}
            />
            <PrimaryButton label={t("cloud.signIn")} loading={busy === "signIn"} disabled={busy != null || !email.trim() || !password} onPress={() => authenticate("signIn")} />
            <SecondaryButton label={t("cloud.createAccount")} loading={busy === "create"} disabled={busy != null || !email.trim() || !password} onPress={() => authenticate("create")} />
          </View>
        )}
      </GlassCard>
    </Screen>
  );
}

const styles = StyleSheet.create({
  form: { gap: DSSpace.s2 },
  label: { fontSize: 12 },
  email: { fontSize: 16, fontWeight: "700", marginBottom: DSSpace.s2 },
  hint: { fontSize: 13, lineHeight: 19 },
  input: { borderWidth: 1, borderRadius: DSRadius.segmentTile, paddingHorizontal: 14, paddingVertical: 12, fontSize: 15 },
});
