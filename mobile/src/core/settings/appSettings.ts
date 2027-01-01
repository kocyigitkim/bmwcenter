import { createMMKV } from "react-native-mmkv";
import { create } from "zustand";
import * as Localization from "expo-localization";
import { currentScope, isSimulated, onScopeChange } from "../session/scope";

export const storage = createMMKV({ id: "quickcar-settings" });

export type UnitSystem = "metric" | "imperial";
export type ConsumptionUnit = "l100km" | "kmPerL" | "mpgUS" | "mpgUK";
export type TemperatureUnit = "celsius" | "fahrenheit";
export type PressureUnit = "kpa" | "bar" | "psi";
export type ThemeMode = "system" | "light" | "dark";
export type FuelType = "gasoline" | "diesel" | "lpg";
export type TripCategory = "personal" | "business" | "other";
export type VehiclePlatform = "universal" | "bmwF30N13" | "bmwFSeries";

export interface AppSettingsState {
  unitSystem: UnitSystem;
  themeMode: ThemeMode;
  consumptionUnit: ConsumptionUnit;
  temperatureUnit: TemperatureUnit;
  languageCode: string;
  autoRecordTrips: boolean;
  startThresholdKmh: number;
  stopDelayS: number;
  pricePerLiter: number;
  currencyCode: string;
  useMockAdapter: boolean;
  autoConnectOnLaunch: boolean;
  lastAdapterId: string | null;
  lastAdapterName: string | null;
  autoReconnect: boolean;
  vehicleName: string;
  fuelType: FuelType;
  tankCapacityL: number;
  displacementL: number;
  volumetricEfficiency: number;
  isTurbo: boolean;
  vehiclePlatform: VehiclePlatform;
  vehicleProfileId: string;
  vehicleMake: string;
  vehicleModel: string;
  vehicleEngineCode: string;
  lastVIN: string;
  vehicleYear: number;
  fuelCalibrationFactor: number;
  speedCalibrationFactor: number;
  applySpeedCorrection: boolean;
  /** How much the instrument cluster over-reads true speed, in percent. Display only. */
  clusterSpeedPct: number;
  /** Constant the cluster adds on top, in km/h. Display only. */
  clusterSpeedOffsetKmh: number;
  /** Dial limits for this vehicle; 0 means "use the vehicle profile default". */
  dialSpeedMaxKmh: number;
  dialRpmMax: number;
  dialRedlineRpm: number;
  spokenAlerts: boolean;
  enableAlerts: boolean;
  backgroundDTCMonitor: boolean;
  useMotionSensors: boolean;
  scoreSensitivity: "early" | "normal" | "calm";
  pressureUnit: PressureUnit;
  defaultTripCategory: TripCategory;
  /** Reimbursement rate per km for the mileage report. Zero means the user has
   * not set one, and no allowance figure is claimed. */
  mileageRatePerKm: number;
  /** The automatic business-hours rule, serialised. Empty until configured. */
  mileageAutoRuleJSON: string;
  saveRoute: boolean;
  lastParkingLatitude: number | null;
  lastParkingLongitude: number | null;
  lastParkingPlaceName: string | null;
  cloudSync: boolean;
  calibrationPromptDismissed: boolean;
  liveTripNotification: boolean;
  backgroundPromptDone: boolean;

  careOverheatWatchdog: boolean;
  careColdShield: boolean;
  careThermalShock: "auto" | "always" | "off";
  careBatteryGuardian: boolean;
  careSensitivity: "early" | "balanced" | "calm";
  careEcoCoach: boolean;
  careSpokenCues: boolean;
  careCueFrequency: "low" | "normal" | "high";
  careGearCoach: boolean;
  carePositiveTones: boolean;
  careWeeklyChallenges: boolean;
  careBadgesStreak: boolean;
  careTripSummaryCard: boolean;
  careHideLocationSharing: boolean;
  careFuelTrimMonitor: boolean;
  careThermostatWatch: boolean;
  careAirflowWatch: boolean;
  careAdaptiveIntervals: boolean;
  careShowSeverityFactor: boolean;
  /** When first-run setup finished. Null while it has never been completed. */
  onboardingCompletedAt: number | null;
  /** Which step the wizard was left on, so it resumes rather than restarts. */
  onboardingStep: number;
  /** Opens Driving Mode automatically when a trip starts recording. */
  driveModeAutoOpen: boolean;


  set: <K extends keyof AppSettingsState>(key: K, value: AppSettingsState[K]) => void;
  /** Re-reads every setting from storage, for after a backup restore. */
  reload: () => void;
}

const defaults = {
  unitSystem: "metric" as UnitSystem,
  themeMode: "dark" as ThemeMode,
  consumptionUnit: "l100km" as ConsumptionUnit,
  temperatureUnit: "celsius" as TemperatureUnit,
  languageCode: Localization.getLocales()[0]?.languageCode ?? "en",
  autoRecordTrips: true,
  startThresholdKmh: 5,
  stopDelayS: 120,
  pricePerLiter: 44.5,
  currencyCode: "TRY",
  useMockAdapter: true,
  autoConnectOnLaunch: true,
  lastAdapterId: null as string | null,
  lastAdapterName: null as string | null,
  autoReconnect: true,
  vehicleName: "",
  fuelType: "gasoline" as FuelType,
  tankCapacityL: 60,
  displacementL: 2.0,
  volumetricEfficiency: 0.85,
  isTurbo: true,
  vehiclePlatform: "universal" as VehiclePlatform,
  vehicleProfileId: "",
  vehicleMake: "",
  vehicleModel: "",
  vehicleEngineCode: "",
  lastVIN: "",
  vehicleYear: 0,
  fuelCalibrationFactor: 1.0,
  speedCalibrationFactor: 1.0,
  applySpeedCorrection: false,
  clusterSpeedPct: 0,
  clusterSpeedOffsetKmh: 0,
  dialSpeedMaxKmh: 0,
  dialRpmMax: 0,
  dialRedlineRpm: 0,
  spokenAlerts: true,
  enableAlerts: true,
  backgroundDTCMonitor: true,
  useMotionSensors: true,
  scoreSensitivity: "normal" as const,
  pressureUnit: "kpa" as PressureUnit,
  defaultTripCategory: "personal" as TripCategory,
  mileageRatePerKm: 0,
  mileageAutoRuleJSON: "",
  saveRoute: true,
  lastParkingLatitude: null as number | null,
  lastParkingLongitude: null as number | null,
  lastParkingPlaceName: null as string | null,
  cloudSync: false,
  calibrationPromptDismissed: false,
  liveTripNotification: true,
  backgroundPromptDone: false,

  careOverheatWatchdog: true,
  careColdShield: true,
  careThermalShock: "auto" as const,
  careBatteryGuardian: true,
  careSensitivity: "balanced" as const,
  careEcoCoach: true,
  careSpokenCues: true,
  careCueFrequency: "normal" as const,
  careGearCoach: true,
  carePositiveTones: true,
  careWeeklyChallenges: true,
  careBadgesStreak: true,
  careTripSummaryCard: true,
  careHideLocationSharing: true,
  careFuelTrimMonitor: true,
  careThermostatWatch: true,
  careAirflowWatch: true,
  careAdaptiveIntervals: true,
  careShowSeverityFactor: true,
  onboardingCompletedAt: null as number | null,
  onboardingStep: 0,
  driveModeAutoOpen: false,

};

/** Settings that describe one car rather than the driver. */
export const VEHICLE_SETTING_KEYS = [
  "vehicleName",
  "fuelType",
  "tankCapacityL",
  "displacementL",
  "volumetricEfficiency",
  "isTurbo",
  "vehiclePlatform",
  "vehicleProfileId",
  "vehicleMake",
  "vehicleModel",
  "vehicleEngineCode",
  "lastVIN",
  "vehicleYear",
  "fuelCalibrationFactor",
  "speedCalibrationFactor",
  "applySpeedCorrection",
  "clusterSpeedPct",
  "clusterSpeedOffsetKmh",
  "dialSpeedMaxKmh",
  "dialRpmMax",
  "dialRedlineRpm",
  "calibrationPromptDismissed",
  "lastParkingLatitude",
  "lastParkingLongitude",
  "lastParkingPlaceName",
] as const;
export type VehicleSettingKey = (typeof VEHICLE_SETTING_KEYS)[number];

/** Learned values: never saved while the simulator is on. */
export const SANDBOXED_SETTING_KEYS = [
  "fuelCalibrationFactor",
  "speedCalibrationFactor",
  "lastParkingLatitude",
  "lastParkingLongitude",
  "lastParkingPlaceName",
] as const;

const vehicleKeys = new Set<string>(VEHICLE_SETTING_KEYS);
const sandboxedKeys = new Set<string>(SANDBOXED_SETTING_KEYS);
const simOverlay = new Map<string, string>();

export function settingStorageKey(key: string, vehicleId?: string): string {
  return vehicleId && vehicleKeys.has(key) ? `settings.vehicle.${vehicleId}.${key}` : `settings.${key}`;
}

function load<K extends keyof typeof defaults>(key: K): (typeof defaults)[K] {
  const k = settingStorageKey(key, currentScope().vehicleId);
  const raw = (isSimulated() ? simOverlay.get(k) : undefined) ?? storage.getString(k);
  if (raw == null) return defaults[key];
  try {
    return JSON.parse(raw) as (typeof defaults)[K];
  } catch {
    return defaults[key];
  }
}

/** Copies each legacy global vehicle setting to the vehicle's own key, only
 * where that is missing. Legacy keys stay, so running it again changes nothing. */
export function migrateLegacyVehicleSettings(vehicleId: string): void {
  for (const key of VEHICLE_SETTING_KEYS) {
    const own = settingStorageKey(key, vehicleId);
    const legacy = storage.getString(`settings.${key}`);
    if (legacy != null && storage.getString(own) == null) storage.set(own, legacy);
  }
}

/** Writes only the settings this vehicle has no value for yet, to real storage. */
export function seedVehicleSettings(vehicleId: string, seed: Partial<Record<VehicleSettingKey, unknown>>): void {
  for (const [key, value] of Object.entries(seed)) {
    const own = settingStorageKey(key, vehicleId);
    if (value !== undefined && storage.getString(own) == null) storage.set(own, JSON.stringify(value));
  }
}

export function copyVehicleSettings(fromId: string, toId: string, exclude: VehicleSettingKey[]): void {
  for (const key of VEHICLE_SETTING_KEYS) {
    if (exclude.includes(key)) continue;
    const raw = storage.getString(settingStorageKey(key, fromId));
    if (raw != null) storage.set(settingStorageKey(key, toId), raw);
  }
}

export const useAppSettings = create<AppSettingsState>((set) => {
  const initial = Object.fromEntries(
    (Object.keys(defaults) as Array<keyof typeof defaults>).map((k) => [k, load(k)])
  ) as typeof defaults;

  return {
    ...initial,
    set: (key, value) => {
      const k = settingStorageKey(String(key), currentScope().vehicleId);
      if (isSimulated() && sandboxedKeys.has(String(key))) simOverlay.set(k, JSON.stringify(value));
      else storage.set(k, JSON.stringify(value));
      set({ [key]: value } as Partial<AppSettingsState>);
    },
    /** Re-reads every setting from storage. Needed after a restore, which
     * writes the keys underneath the store. */
    reload: () => {
      set(
        Object.fromEntries(
          (Object.keys(defaults) as Array<keyof typeof defaults>).map((k) => [k, load(k)])
        ) as Partial<AppSettingsState>
      );
    },
  };
});

onScopeChange(() => {
  simOverlay.clear();
  useAppSettings.getState().reload();
});
