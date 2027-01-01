import { AudioAnnouncer } from "./audioAnnouncer";
import { useAlertEngine } from "./alertEngine";
import { cueScheduler } from "../care/cueScheduler";
import { useCareCoordinator } from "../care/careCoordinator";

export function stopSpokenAlertOutput(): void {
  cueScheduler.clearPending();
  AudioAnnouncer.stop();
}

export function disableAppAlertsImmediately(): void {
  stopSpokenAlertOutput();
  useAlertEngine.setState({ activeAlerts: [], stickyAlerts: [], newDTCFlag: false });
  useCareCoordinator.setState({ activeChips: [], fullScreenCue: undefined });
}
