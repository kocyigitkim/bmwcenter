/**
 * "Match the instrument cluster": cars' speedometers over-read true speed by a few
 * percent plus a few km/h, while OBD speed is close to true. This turns the OBD speed
 * into what the cluster would show. It is for display only; distance, odometer, trip
 * statistics and consumption keep using the true speed.
 */
export interface ClusterSpeedSettings {
  applySpeedCorrection: boolean;
  speedCalibrationFactor: number;
  clusterSpeedPct: number;
  clusterSpeedOffsetKmh: number;
}

export const CLUSTER_PCT_RANGE = [-5, 15] as const;
export const CLUSTER_OFFSET_RANGE = [0, 10] as const;

export function clusterSpeedKmh(obdKmh: number, s: ClusterSpeedSettings): number {
  // The GPS calibration (when on) first turns OBD speed into true speed.
  const truth = obdKmh * (s.applySpeedCorrection ? s.speedCalibrationFactor : 1);
  if (!(truth > 0.5)) return truth;
  return truth * (1 + s.clusterSpeedPct / 100) + s.clusterSpeedOffsetKmh;
}

/** The percentage that makes `appKmh` read as `clusterKmh`, given the constant offset already set. */
export function clusterPctFromReadings(clusterKmh: number, appKmh: number, offsetKmh = 0): number | undefined {
  if (!(clusterKmh > 0) || !(appKmh > 0)) return undefined;
  const pct = ((clusterKmh - offsetKmh) / appKmh - 1) * 100;
  return Math.min(Math.max(Math.round(pct * 10) / 10, CLUSTER_PCT_RANGE[0]), CLUSTER_PCT_RANGE[1]);
}
