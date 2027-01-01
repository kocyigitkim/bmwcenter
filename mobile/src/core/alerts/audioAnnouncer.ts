import * as Speech from "expo-speech";
import { useAppSettings } from "../settings/appSettings";
import type { AlertSeverity, CueSeverity } from "./alertTypes";

function playTones(count: number) {
  // expo doesn't expose a system-sound API;
  // the spoken utterance itself is the primary cue on this platform.
  void count;
}

function speak(text: string, languageCode: string) {
  Speech.stop();
  playTones(1);
  Speech.speak(text, { language: languageCode, rate: 1.0 });
}

export const AudioAnnouncer = {
  stop() {
    Speech.stop();
  },

  announce(text: string, severity: AlertSeverity) {
    const settings = useAppSettings.getState();
    if (!settings.enableAlerts || !settings.spokenAlerts) return;
    if (severity === "info") return;
    speak(text, settings.languageCode);
  },

  /** Spoken alerts is the master switch for every spoken cue, including overheat warnings. */
  announceCare(text: string, severity: CueSeverity, cueId = "") {
    void cueId;
    const settings = useAppSettings.getState();
    if (!settings.enableAlerts || !settings.spokenAlerts) return;
    if ((severity === "coach" || severity === "celebration") && !(settings.careSpokenCues || severity === "celebration")) return;
    speak(text, settings.languageCode);
  },
};
