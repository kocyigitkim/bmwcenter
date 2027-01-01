import type { DTC, DTCStatus } from "./vehicleSnapshot";
import { extractMessages } from "./obdMessages";

export type OBDFrameParseResult =
  | { kind: "value"; bytes: number[] }
  | { kind: "noData" }
  | { kind: "retry" }
  | { kind: "badResponse"; raw: string }
  | { kind: "disconnected" };

function isHexDigit(c: string): boolean {
  return /^[0-9A-Fa-f]$/.test(c);
}

function filterHex(s: string): string {
  return Array.from(s)
    .filter(isHexDigit)
    .join("");
}

/**
 * @param sentCommand the command that was written to the adapter, if known. When
 *   provided, a response line that is just an echo of that command (e.g. echo
 *   wasn't successfully disabled via ATE0) is filtered out before data extraction,
 *   same as the other adapter noise lines below.
 */
export function parse(
  response: string,
  expectedPID: number,
  byteCount: number,
  sentCommand?: string
): OBDFrameParseResult {
  const upper = response.toUpperCase();
  if (upper.includes("UNABLE TO CONNECT")) return { kind: "disconnected" };
  if (upper.includes("NO DATA")) return { kind: "noData" };
  if (upper.trim() === "?") return { kind: "badResponse", raw: "?" };
  if (upper.includes("STOPPED") || upper.includes("CAN ERROR") || upper.includes("BUFFER FULL")) {
    return { kind: "retry" };
  }

  const echo = sentCommand?.toUpperCase().trim();
  const lines = upper
    .replace(/\r/g, "\n")
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith("SEARCHING") && l !== ">" && !l.startsWith("OK") && l !== echo);

  for (const line of lines) {
    const bytes = extractDataBytes(line, expectedPID, byteCount);
    if (bytes) return { kind: "value", bytes };
  }
  return { kind: "badResponse", raw: response };
}

export function extractDataBytes(line: string, expectedPID: number, byteCount: number): number[] | undefined {
  // Prefer space-separated tokens (handles 11-bit CAN IDs like "7E8")
  const tokens = line.split(/\s+/).filter(Boolean);
  let bytes: number[] = [];
  if (tokens.length >= 2 && tokens.some((t) => t.length === 1 || t.length === 2)) {
    for (const token of tokens) {
      const t = filterHex(token);
      if (!t) continue;
      if (t.length === 3) {
        // 11-bit CAN header — keep low byte for scanning continuity
        const hi = parseInt(t.slice(0, 1), 16);
        const lo = parseInt(t.slice(1, 3), 16);
        if (!Number.isNaN(hi) && !Number.isNaN(lo)) {
          bytes.push(hi, lo);
        }
        continue;
      }
      if (t.length % 2 === 1) continue;
      for (let i = 0; i < t.length; i += 2) {
        const b = parseInt(t.slice(i, i + 2), 16);
        if (!Number.isNaN(b)) bytes.push(b);
      }
    }
  }
  if (bytes.length < 2 + byteCount) {
    const hex = filterHex(line);
    if (hex.length < 2 + byteCount * 2) return undefined;
    // Drop leading nibble if odd length (common with 7E8… concatenated)
    const startOffset = hex.length % 2;
    bytes = [];
    let idx = startOffset;
    while (idx < hex.length) {
      const next = Math.min(idx + 2, hex.length);
      if (next - idx !== 2) break;
      const b = parseInt(hex.slice(idx, next), 16);
      if (Number.isNaN(b)) break;
      bytes.push(b);
      idx = next;
    }
  }
  if (bytes.length < 2 + byteCount) return undefined;

  // Find 41 (mode 01 + 0x40) then PID
  for (let i = 0; i < bytes.length; i++) {
    if (bytes[i] === 0x41 && i + 1 < bytes.length && bytes[i + 1] === expectedPID) {
      const start = i + 2;
      const end = start + byteCount;
      if (end > bytes.length) return undefined;
      return bytes.slice(start, end);
    }
  }
  return undefined;
}

/** Mode 22 positive response: `62 <DID_H> <DID_L> <data…>`
 * Handles spaced frames, CAN id `7E8`, and ISO-TP length prefixes. */
export function parseMode22(response: string, did: number): number[] | undefined {
  const upper = response.toUpperCase();
  if (upper.includes("NO DATA") || upper.includes("UNABLE TO CONNECT")) return undefined;
  if (upper.trim() === "?") return undefined;

  const didHi = (did >> 8) & 0xff;
  const didLo = did & 0xff;

  const lines = upper
    .replace(/\r/g, "\n")
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && !l.startsWith("SEARCHING") && l !== ">" && !l.startsWith("OK"));

  for (const line of lines) {
    // Strip ISO-TP continuum prefixes: "0:", "1:", "014:" etc.
    let work = line;
    const colonIdx = work.indexOf(":");
    if (colonIdx >= 0) {
      const head = filterHex(work.slice(0, colonIdx));
      if (head.length > 0 && head.length <= 3) {
        work = work.slice(colonIdx + 1).trim();
      }
    }
    const tokens = work.split(/\s+/).filter(Boolean);
    const bytes: number[] = [];
    for (const token of tokens) {
      let t = filterHex(token);
      if (!t) continue;
      // Only skip real 11-bit ECU addresses (7E0–7EF), not ISO-TP lengths like 00A/014.
      if (t.length === 3 && t.startsWith("7E")) continue;
      if (t.length % 2 === 1) {
        // Odd length: keep as nibble-pairs from the right if long enough, else skip.
        if (t.length < 3) continue;
      }
      const hexPairs = t.length % 2 === 1 ? t.slice(1) : t;
      for (let i = 0; i < hexPairs.length; i += 2) {
        const b = parseInt(hexPairs.slice(i, i + 2), 16);
        if (!Number.isNaN(b)) bytes.push(b);
      }
    }
    const data = mode22Payload(bytes, didHi, didLo);
    if (data) return data;
  }

  // Fallback: continuous hex, scan for 62 DID anywhere (skip leading odd nibble).
  const hex = filterHex(upper);
  if (hex.length < 8) return undefined;
  for (let start = 0; start <= 1; start++) {
    const bytes: number[] = [];
    let idx = start;
    while (hex.length - idx >= 2) {
      const b = parseInt(hex.slice(idx, idx + 2), 16);
      if (Number.isNaN(b)) break;
      bytes.push(b);
      idx += 2;
    }
    const data = mode22Payload(bytes, didHi, didLo);
    if (data) return data;
  }
  return undefined;
}

function mode22Payload(bytes: number[], didHi: number, didLo: number): number[] | undefined {
  if (bytes.length < 3) return undefined;
  for (let i = 0; i < bytes.length; i++) {
    if (bytes[i] === 0x62 && i + 2 < bytes.length && bytes[i + 1] === didHi && bytes[i + 2] === didLo) {
      return bytes.slice(i + 3);
    }
  }
  return undefined;
}

/** BMW F30/N13 MEVD1725 oil temp — Mode 22 DID `D3B0`: °C = A − 40. */
export function bmwOilTempC(bytes: number[]): number | undefined {
  const a = bytes[0];
  if (a == null) return undefined;
  const celsius = a - 40;
  return celsius > -40 && celsius < 160 ? celsius : undefined;
}

/** Legacy Torque F20/N13 DID `4402`: `(A*256+B)*191.25/255-48`. */
export function bmwOilTempLegacy4402C(bytes: number[]): number | undefined {
  if (bytes.length < 2) {
    const a = bytes[0];
    if (a == null) return undefined;
    const alt = a - 40;
    return alt > -40 && alt < 160 ? alt : undefined;
  }
  const raw = bytes[0]! * 256 + bytes[1]!;
  const celsius = (raw * 191.25) / 255.0 - 48.0;
  return celsius > -40 && celsius < 160 ? celsius : undefined;
}

/** BMW N13 oil pressure (Mode 22 DID 586F). Byte A scales to absolute hPa; gauge bar vs atmosphere. */
export function bmwOilPressureBar(bytes: number[], ambientBaroKpa?: number): number | undefined {
  const a = bytes[0];
  if (a == null) return undefined;
  // Community calibration: A≈9 → ~1058 hPa absolute at rest.
  const absHpa = a * 117.556;
  const atmHpa = (ambientBaroKpa ?? 101.3) * 10.0;
  const gaugeBar = (absHpa - atmHpa) / 1000.0;
  return gaugeBar > -0.5 && gaugeBar < 10 ? gaugeBar : undefined;
}

export type DTCService = DTCStatus;
export type DTCReadFailure = "noData" | "error" | "negative" | "unparseable";
/** `ok` with no codes means the car answered and has none; `ok: false` means the read failed. */
export type DTCReadResult = { ok: true; codes: DTC[]; ecus: number } | { ok: false; reason: DTCReadFailure };

const REPLY_BYTE: Record<DTCService, number> = { stored: 0x43, pending: 0x47, permanent: 0x4a };
const LETTERS = ["P", "C", "B", "U"];
const PAD = new Set([0x00, 0x55, 0xaa]);

function decodeDtcPairs(bytes: number[]): string[] {
  const out: string[] = [];
  for (let i = 0; i + 1 < bytes.length; i += 2) {
    const a = bytes[i]!;
    const b = bytes[i + 1]!;
    if (a === 0 && b === 0) continue;
    const hex = (((a & 0x0f) << 8) | b).toString(16).toUpperCase().padStart(3, "0");
    out.push(`${LETTERS[a >> 6]}${(a & 0x30) >> 4}${hex}`);
  }
  return out;
}

/** CAN: first byte is the code count. Returns undefined when the payload cannot be one. */
function canCodes(payload: number[], strictPad: boolean): string[] | undefined {
  const n = payload[0];
  if (n == null || 1 + 2 * n > payload.length) return undefined;
  if (strictPad && !payload.slice(1 + 2 * n).every((b) => PAD.has(b))) return undefined;
  return decodeDtcPairs(payload.slice(1, 1 + 2 * n));
}

function nonCanCodes(payload: number[]): string[] | undefined {
  return payload.length > 0 && payload.length % 2 === 0 ? decodeDtcPairs(payload) : undefined;
}

/** Codes starting P0/P2 are what a real powertrain fault looks like; used only to settle ambiguous shapes. */
function plausibility(codes: string[]): number {
  return codes.reduce((n, c) => n + (c.startsWith("P0") || c.startsWith("P2") ? 1 : -1), 0);
}

function decodePayload(payload: number[], protocol: "can" | "nonCan" | undefined): string[] | undefined {
  if (protocol === "can") return canCodes(payload, false);
  if (protocol === "nonCan") return nonCanCodes(payload);
  const can = canCodes(payload, true);
  const non = nonCanCodes(payload);
  if (can && non) return plausibility(non) > plausibility(can) ? non : can;
  return can ?? non;
}

/**
 * Parses a Mode 03 / 07 / 0A reply, per ECU. Only a message whose first byte is the
 * reply to the requested service counts; status text, echo, padding, headers and
 * negative responses never become codes.
 * @param protocol the bus type when known (ATDPN); otherwise it is judged from the payload shape.
 */
export function parseDTCReply(
  response: string,
  service: DTCService,
  opts: { protocol?: "can" | "nonCan"; sentCommand?: string } = {}
): DTCReadResult {
  const { messages, errorText } = extractMessages(response, { sentCommand: opts.sentCommand });
  const reply = REPLY_BYTE[service];
  const codes = new Set<string>();
  let ecus = 0;
  let negative: number | undefined;
  let bad = 0;
  for (const m of messages) {
    if (m.bytes[0] === 0x7f) {
      negative = m.bytes[2] ?? 0;
      continue;
    }
    const decoded =
      m.bytes[0] === reply && m.complete
        ? decodePayload(m.bytes.slice(1), opts.protocol ?? (m.kind === "unknown" ? undefined : m.kind))
        : undefined;
    if (!decoded) {
      bad++;
      continue;
    }
    ecus++;
    decoded.forEach((c) => codes.add(c));
  }
  if (ecus > 0) {
    const now = Date.now();
    return { ok: true, ecus, codes: [...codes].map((code) => ({ code, status: service, firstSeen: now })) };
  }
  if (negative != null) {
    // 0A (and sometimes 07) is optional: serviceNotSupported / subFunctionNotSupported is a clean "none".
    return service !== "stored" && (negative === 0x11 || negative === 0x12)
      ? { ok: true, ecus: 0, codes: [] }
      : { ok: false, reason: "negative" };
  }
  if (bad > 0) return { ok: false, reason: "unparseable" };
  if (errorText) return { ok: false, reason: "error" };
  // Silence is normal for the optional services, but the car must answer 03 even with no codes (43 00).
  return service === "stored" ? { ok: false, reason: "noData" } : { ok: true, ecus: 0, codes: [] };
}

/** Codes only; a failed read yields none. Callers that must tell the two apart use `parseDTCReply`. */
export function parseDTCResponse(response: string, status: DTCStatus = "stored"): DTC[] {
  const r = parseDTCReply(response, status);
  return r.ok ? r.codes : [];
}

/** ISO-TP multi-frame VIN (Mode 09 PID 02). */
export function parseVIN(response: string): string | undefined {
  const upper = response.toUpperCase();
  const lines = upper
    .replace(/\r/g, "\n")
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && l !== ">");

  let hex = "";
  for (const line of lines) {
    let s = line;
    const colon = s.indexOf(":");
    if (colon >= 0) s = s.slice(colon + 1);
    // Drop leading length nibble lines like "014"
    if (s.length === 3 && Array.from(s).every(isHexDigit)) continue;
    hex += filterHex(s);
  }
  if (hex.length < 6) return undefined;
  const bytes: number[] = [];
  let idx = 0;
  while (idx < hex.length) {
    const next = Math.min(idx + 2, hex.length);
    if (next - idx !== 2) break;
    const b = parseInt(hex.slice(idx, next), 16);
    if (Number.isNaN(b)) break;
    bytes.push(b);
    idx = next;
  }
  // Find 49 02 01 prefix
  const start = bytes.indexOf(0x49);
  if (start < 0 || start + 2 >= bytes.length || bytes[start + 1] !== 0x02) return undefined;
  const payloadStart = start + 3;
  if (payloadStart >= bytes.length) return undefined;
  const ascii = bytes
    .slice(payloadStart)
    .filter((b) => b >= 32 && b < 127)
    .map((b) => String.fromCharCode(b))
    .join("");
  const vin = ascii.replace(/[^A-Za-z0-9]/g, "");
  if (vin.length === 17) return vin;
  return vin.length >= 17 ? vin.slice(0, 17) : undefined;
}
