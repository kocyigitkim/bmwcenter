import { MODE22_TABLE } from "../mode22Table";

/** The simulated drive both Mode 01 and Mode 22 answers are derived from. */
export interface DriveState {
  t: number;
  phase: number;
  rpm: number;
  speedKmh: number;
  coolant: number;
  /** 0..1 engine load, the positive half of the drive cycle. */
  load: number;
}

export function driveState(elapsedS: number): DriveState {
  const phase = (elapsedS % 60) / 60;
  const load = Math.max(0, Math.sin(phase * Math.PI * 2));
  return {
    t: elapsedS,
    phase,
    rpm: Math.round(850 + load * 2200),
    speedKmh: Math.max(0, Math.round(Math.sin(phase * Math.PI * 2 - 0.3) * 90)),
    coolant: Math.min(92, 20 + elapsedS * 0.5),
    load,
  };
}

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));
/** Deterministic wobble, so values look alive and tests stay repeatable. */
const noise = (did: number, t: number, amp: number) => (Math.sin(t * 7.3 + did) * 0.6 + Math.sin(t * 2.1 + did * 3) * 0.4) * amp;
const warm = (t: number, from: number, to: number, tau: number) => from + (to - from) * (1 - Math.exp(-t / tau));

const AMBIENT_HPA = 1013;
const THROTTLE_PCT = (s: DriveState) => (30 + s.load * 150) / 2.55; // same as the Mode 01 throttle answer
const BOOST_FRAC = (s: DriveState) => clamp(s.load * ((s.rpm - 1200) / 2000), 0, 1);
const PRESSURE_BEFORE_THROTTLE = (s: DriveState) => AMBIENT_HPA + BOOST_FRAC(s) * 1000 + noise(0x4205, s.t, 6);
const OIL_HPA = (s: DriveState) => 1200 + s.rpm * 0.9 + noise(0x586f, s.t, 25);
const MAF = (s: DriveState) => (s.rpm / 1000) * (10 + s.load * 60) + noise(0x4abc, s.t, 1);
const OIL_C = (s: DriveState) => warm(s.t, 18, 104, 300);
const GEARBOX_C = (s: DriveState) => warm(s.t, 18, 90, 600);
const BATT_V = (s: DriveState) => (s.t < 3 ? 12.4 : 14.1 + Math.sin(s.t / 5) * 0.12);
const IGN = (did: number) => (s: DriveState) => 30 - s.load * 20 - (s.rpm - 850) / 400 + noise(did, s.t, 0.4);
const KNOCK = (did: number) => (s: DriveState) => 0.3 + s.load * 0.2 + Math.abs(noise(did, s.t, 0.08));

/** One model per DID in the table, in the table's own unit. */
const MODEL: Record<number, (s: DriveState) => number> = {
  0x4300: (s) => s.coolant,
  0x4402: (s) => OIL_C(s) + noise(0x4402, s.t, 0.3),
  0x4425: (s) => OIL_C(s) - 2 + noise(0x4425, s.t, 0.2),
  0x586f: OIL_HPA,
  0x4201: () => AMBIENT_HPA,
  0x4436: (s) => OIL_HPA(s) + AMBIENT_HPA, // absolute = gauge + ambient
  0x5862: (s) => (OIL_HPA(s) + 15) / 10, // kPa
  0x5811: () => 4,
  0x4205: PRESSURE_BEFORE_THROTTLE,
  0x4ab0: (s) => AMBIENT_HPA + BOOST_FRAC(s) * 1000 + (s.load > 0.05 ? 40 : 0),
  0x4a2d: (s) => 300 + (THROTTLE_PCT(s) / 100) * (PRESSURE_BEFORE_THROTTLE(s) - 300) + noise(0x4a2d, s.t, 4),
  0x580b: (s) => 300 + (THROTTLE_PCT(s) / 100) * (PRESSURE_BEFORE_THROTTLE(s) - 300) + noise(0x580b, s.t, 4),
  0x4651: (s) => 20 + BOOST_FRAC(s) * 60 + noise(0x4651, s.t, 1),
  0x4aab: (s) => 20 + BOOST_FRAC(s) * 60 + noise(0x4aab, s.t, 1.5),
  0x4abc: MAF,
  0x58ef: (s) => 5 + s.load * 12 + (s.rpm / 6000) * 3 + noise(0x58ef, s.t, 0.1), // MPa
  0x5837: (s) => 5 + s.load * 12 + (s.rpm / 6000) * 3 + 0.2, // MPa
  0x58f3: (s) => 500 + s.load * 60 + noise(0x58f3, s.t, 4), // kPa
  0x4521: (s) => MAF(s) / 14.7,
  0x583b: (s) => Math.max(0, 45 - s.t * 0.002),
  0x582c: (s) => 1 - s.load * 0.05 + noise(0x582c, s.t, 0.01),
  0x4a6c: (s) => noise(0x4a6c, s.t, 0.02),
  0x4a85: (s) => 1 + noise(0x4a85, s.t, 0.01),
  0x4a49: IGN(0x4a49),
  0x4a4a: IGN(0x4a4a),
  0x4a4c: IGN(0x4a4c),
  0x4a4d: IGN(0x4a4d),
  0x4a37: KNOCK(0x4a37),
  0x4a39: KNOCK(0x4a39),
  0x4a3b: KNOCK(0x4a3b),
  0x4a3c: KNOCK(0x4a3c),
  0x4b23: () => 0,
  0x4b25: () => 0,
  0x4b31: (s) => (s.t > 600 ? 1 : 0), // the one rare misfire
  0x4b32: () => 0,
  0x4506: (s) => 5 + s.load * 25 + s.rpm / 200,
  0x4507: (s) => 3 + s.load * 15 + s.rpm / 400,
  0x4602: (s) => 0.5 + s.load * 8.5,
  0x5817: () => 20,
  0x580f: (s) => 20 + BOOST_FRAC(s) * 15 + (s.speedKmh / 90) * 3,
  0x58d5: (s) => 22 + BOOST_FRAC(s) * 40,
  0x4ad5: (s) => 20 + Math.min(s.coolant - 20, 60) * 0.25,
  0x5821: (s) => 30 + (s.coolant - 20) * 0.5,
  0x4650: GEARBOX_C,
  0x582e: (s) => GEARBOX_C(s) + noise(0x582e, s.t, 0.5),
  0x5854: (s) => warm(s.t, 20, 26, 900),
  0x460a: (s) => BATT_V(s),
  0x5853: (s) => BATT_V(s) + noise(0x5853, s.t, 0.02),
  0x5852: (s) => 5 + s.load * 10 + noise(0x5852, s.t, 0.3),
  0x4604: (s) => 20 + s.load * 25 + noise(0x4604, s.t, 0.5),
  0x460f: (s) => 80 + 2 * Math.sin(s.t / 300),
  0x4807: (s) => s.rpm,
  0x4ab1: (s) => s.speedKmh,
  0x5881: (s) => (s.speedKmh < 3 ? 0 : Math.min(6, 1 + Math.floor(s.speedKmh / 18))),
  0x5891: (s) => 20 + s.load * 230,
  0x4600: THROTTLE_PCT,
  0x480b: (s) => THROTTLE_PCT(s) * 0.95,
  0x58ea: (s) => 40 + (s.coolant - 20) * 1.5,
  0x587f: (s) => (s.coolant > 100 ? (s.coolant - 100) * 10 : 0),
  0x4ab4: (s) => 123_456 + s.t,
  // Oil level (about 65 mm), status and fault flags.
  0x4409: (s) => 65 + noise(0x4409, s.t, 0.6),
  0x442c: () => 65,
  0x440f: (s) => 65 + noise(0x440f, s.t, 0.2),
  0x5865: () => 65,
  0x5866: () => 70,
  0x4405: (s) => 2300 + noise(0x4405, s.t, 8),
  0x5833: () => 0,
  0x4424: () => 0,
};

/** The simulated value of a DID in the table's unit; undefined for a DID the table does not have. */
export function mode22Model(did: number, s: DriveState): number | undefined {
  return MODEL[did]?.(s);
}

/** Table value -> payload bytes, clamped to what the DID's type and scaling can carry. */
export function encodeMode22(did: number, value: number): number[] | undefined {
  const r = MODE22_TABLE.find((x) => x.did === did);
  if (!r) return undefined;
  const bits = 8 * r.size;
  const lo = r.signed ? -(2 ** (bits - 1)) : 0;
  const hi = r.signed ? 2 ** (bits - 1) - 1 : 2 ** bits - 1;
  let raw = clamp(Math.round((value - r.add) / r.mul), lo, hi);
  if (raw < 0) raw += 2 ** bits;
  return Array.from({ length: r.size }, (_, i) => Math.floor(raw / 2 ** (8 * (r.size - 1 - i))) & 0xff);
}

export function mode22Bytes(did: number, s: DriveState): number[] | undefined {
  const v = mode22Model(did, s);
  return v == null ? undefined : encodeMode22(did, v);
}
