/**
 * BMW Mode 22 (UDS ReadDataByIdentifier) over an ELM327, ported from the Swift ExtendedPIDSession.
 *
 * Requests go out on the functional 7DF (this car answers there, physical 7E0 gives NO DATA),
 * with 7E0 and BMW extended addressing as fallbacks. Definitions are generated from the BMW MEVD17.2.5 table.
 * Headers stay off (ATH0) like the rest of the app; several ECUs may answer one request, so the
 * parser looks at every message and prefers a positive value over another ECU's refusal.
 */
import type { VehicleSnapshot } from "./vehicleSnapshot";
import { bmwOilTempLegacy4402C } from "./obdFrameParser";
import { MODE22_TABLE, type Mode22Row } from "./mode22Table";
import { extractMessages } from "./obdMessages";

/** `functional`: 7DF. `physical`: 7E0. `bmwExt`: tester 6F1 -> DME 12, reply 612. */
export type Mode22Addressing = "functional" | "physical" | "bmwExt";
export type Mode22Tier = "fast" | "medium" | "slow" | "rare";

export const TIER_MS: Record<Mode22Tier, number> = { fast: 500, medium: 2000, slow: 5000, rare: 30_000 };
/** A DID that does not answer is asked again at this slow rate; it is never given up for good. */
export const RETRY_MS = 30_000;
export const TRIP_SLOW_MS = 15_000;
export const REDISCOVER_MS = 12_000;
const MIN_DISCOVER_GAP_MS = 3000;

export type Mode22Key =
  | "oilTempC" | "coolantMode22C" | "boostActualKpa" | "boostSetpointKpa" | "fuelRailBar" | "oilPressureBar"
  | "transmissionOilTempC" | "timingMode22Deg" | "throttleMode22Pct" | "pedalMode22Pct" | "mafKgh"
  | "vanosIntakeDeg" | "vanosExhaustDeg" | "lowPressureFuelBar" | "ambientMode22C" | "batterySocPct";

/**
 * Fallback through a dynamically defined identifier (2C 03 F3 00 / 2C 01 F3 00 hi lo 01 nn, then 22 F3 00).
 * OFF: the define request is 8 bytes, one more than a CAN single frame carries, and a plain ELM327 sends
 * only single frames, so the adapter would answer `?`. Flip it only with an adapter that sends ISO-TP.
 */
export const DYNAMIC_FALLBACK_ENABLED = false;

export interface Mode22Def {
  id: string;
  did: number;
  /** i18n key of the name. */
  nameKey: string;
  group: string;
  size: number;
  unit: string;
  tier: Mode22Tier;
  /** Polled while driving (snapshot-mapped or a helper for one); the rest only while the raw screen is open. */
  poll: boolean;
  /** Unverified DIDs: always asked on their own, so a refusal can never disturb a batch. */
  single: boolean;
  formula: string;
  /** Snapshot field this feeds, if any. */
  key?: Mode22Key;
  /** Value in `unit` (table scaling). */
  decode: (bytes: number[]) => number | undefined;
  /** Table value -> snapshot value; `val` reads another DID's latest good value. */
  toSnapshot?: (v: number, val: (did: number) => number | undefined) => number | undefined;
}

/** Which DIDs feed the snapshot, how often, and how the table value converts. Everything else is raw-screen only. */
const SNAPSHOT: Record<number, { key?: Mode22Key; tier: Mode22Tier; conv?: Mode22Def["toSnapshot"] }> = {
  0x4402: { key: "oilTempC", tier: "medium" },
  0x4650: { key: "transmissionOilTempC", tier: "slow" },
  0x586f: { key: "oilPressureBar", tier: "medium", conv: (v) => v / 1000 },
  0x4201: { tier: "slow" }, // ambient pressure, the reference for the two boost values
  0x4205: { key: "boostActualKpa", tier: "fast", conv: (v, val) => { const a = val(0x4201); return a == null ? undefined : (v - a) / 10; } },
  0x4ab0: { key: "boostSetpointKpa", tier: "medium", conv: (v, val) => { const a = val(0x4201); return a == null ? undefined : (v - a) / 10; } },
  0x58ef: { key: "fuelRailBar", tier: "medium", conv: (v) => v * 10 },
  0x58f3: { key: "lowPressureFuelBar", tier: "medium", conv: (v) => v / 100 },
  0x4506: { key: "vanosIntakeDeg", tier: "medium" },
  0x4507: { key: "vanosExhaustDeg", tier: "medium" },
  0x4abc: { key: "mafKgh", tier: "fast" },
  0x460f: { key: "batterySocPct", tier: "slow" },
  0x4a49: { key: "timingMode22Deg", tier: "fast" },
  0x4600: { key: "throttleMode22Pct", tier: "fast" },
  0x480b: { key: "pedalMode22Pct", tier: "fast" },
  0x4300: { key: "coolantMode22C", tier: "slow" },
  0x5817: { key: "ambientMode22C", tier: "slow" },
};

function formulaOf(r: Mode22Row): string {
  const base = r.size === 1 ? "A" : r.size === 2 ? "(A*256+B)" : "(A*2^24+B*2^16+C*256+D)";
  const add = r.add === 0 ? "" : ` ${r.add < 0 ? "-" : "+"} ${Math.abs(r.add)}`;
  return `${r.signed ? "signed " : ""}${base}*${r.mul}${add}`;
}

function decodeRow(r: Mode22Row, bytes: number[]): number | undefined {
  if (bytes.length < r.size) return undefined;
  let raw = 0;
  for (let i = 0; i < r.size; i++) raw = raw * 256 + bytes[i]!;
  if (r.signed && raw >= 2 ** (8 * r.size - 1)) raw -= 2 ** (8 * r.size);
  return raw * r.mul + r.add;
}

const ALL_DEFS: Mode22Def[] = MODE22_TABLE.map((r) => {
  const hex = r.did.toString(16).toUpperCase();
  const m = SNAPSHOT[r.did];
  return {
    id: `m${hex}`, did: r.did, nameKey: `m22.${hex.toLowerCase()}`, group: r.group, size: r.size, unit: r.unit,
    tier: m?.tier ?? "rare", poll: !!m, single: r.group === "experimental", formula: formulaOf(r), key: m?.key,
    // Oil temperature keeps its plausibility window and one-byte fallback; it is the one DID confirmed on the car.
    decode: r.did === 0x4402 ? (b) => bmwOilTempLegacy4402C(b) : (b) => decodeRow(r, b),
    toSnapshot: m?.conv,
  };
});

export const MODE22_GROUPS = ["oil", "boost", "fuel", "ignition", "valvetrain", "temps", "electrical", "drivetrain", "other", "experimental"];

/** The Mode 22 values a vehicle profile's `pidPack` enables. Universal profiles have none. */
export function mode22Defs(pidPack: string | undefined): Mode22Def[] {
  return pidPack === "bmwFSeries" || pidPack === "bmwF30N13" ? ALL_DEFS : [];
}

/** Which Mode 22 pack applies: the simulator always gets the N13 table, a real adapter follows the vehicle profile. */
export function mode22Platform(o: { simulated: boolean; pidPack: string; vehiclePlatform: string }): string {
  if (o.simulated) return "bmwF30N13";
  return o.pidPack !== "universal" ? o.pidPack : o.vehiclePlatform;
}

/** Functional 7DF first, then the profile's declared addressing, else physical then BMW extended. */
export function addressingPlan(declared?: "physical" | "bmwExt"): Mode22Addressing[] {
  return declared ? ["functional", declared] : ["functional", "physical", "bmwExt"];
}

export function mode22Request(did: number): string {
  return `22${did.toString(16).toUpperCase().padStart(4, "0")}`;
}

export function setupCommands(a: Mode22Addressing): string[] {
  switch (a) {
    case "functional":
      return ["ATSH7DF"];
    case "physical":
      return ["ATSH7E0"];
    case "bmwExt":
      return ["ATSH6F1", "ATCEA12", "ATCRA612", "ATFCSH6F1", "ATFCSD12300000", "ATFCSM1"];
  }
}

/** Back to normal OBD: functional 7DF, default receive filter, no extended address, default flow control. */
export function restoreCommands(a: Mode22Addressing): string[] {
  return a === "bmwExt" ? ["ATCEA", "ATAR", "ATFCSM0", "ATSH7DF"] : ["ATAR", "ATSH7DF"];
}

export function headerOf(a: Mode22Addressing): string {
  return a === "functional" ? "7DF" : a === "physical" ? "7E0" : "6F1";
}

export type Mode22Reply =
  | { kind: "value"; bytes: number[] }
  | { kind: "negative"; nrc: number }
  | { kind: "pending" }
  | { kind: "noData" }
  | { kind: "unsupported" }
  | { kind: "error" };

/** The marker may follow an extended-address byte and a PCI byte, so look in the first few positions. */
function findAt(b: number[], match: (i: number) => boolean): number {
  for (let i = 0; i <= 3; i++) if (match(i)) return i;
  return -1;
}

/** Looks at every ECU's message: a positive value wins over a refusal from another ECU. */
export function parseMode22Reply(raw: string, did: number, sentCommand?: string): Mode22Reply {
  const hi = (did >> 8) & 0xff;
  const lo = did & 0xff;
  let negative: Mode22Reply | undefined;
  let pending = false;
  let last = extractMessages(raw, { sentCommand });
  for (const extended of [false, true]) {
    last = extractMessages(raw, { sentCommand, extended });
    for (const m of last.messages) {
      if (!m.complete) continue;
      const b = m.bytes;
      const v = findAt(b, (i) => b[i] === 0x62 && b[i + 1] === hi && b[i + 2] === lo);
      if (v >= 0) return { kind: "value", bytes: b.slice(v + 3) };
      const n = findAt(b, (i) => b[i] === 0x7f && b[i + 1] === 0x22 && b[i + 2] != null);
      if (n >= 0) {
        if (b[n + 2] === 0x78) pending = true;
        else negative ??= { kind: "negative", nrc: b[n + 2]! };
      }
    }
  }
  if (pending) return { kind: "pending" };
  if (negative) return negative;
  if (last.errorText === "?") return { kind: "unsupported" };
  if (last.errorText) return { kind: "error" };
  return last.noData || last.messages.length === 0 ? { kind: "noData" } : { kind: "error" };
}

export interface Mode22Status {
  state: "idle" | "ok" | "noReply" | "negative" | "adapterUnsupported" | "protocol";
  addressing?: Mode22Addressing;
  nrc?: number;
}

export type Mode22ResultState = "waiting" | "ok" | "negative" | "noData" | "error";

/** The latest raw outcome for one DID, for the raw Mode 22 screen. */
export interface Mode22Result {
  state: Mode22ResultState;
  nrc?: number;
  /** Payload after `62 hi lo`. */
  raw?: number[];
  rawText?: string;
  value?: number;
  header?: string;
  /** How the last good value was obtained. */
  method?: "direct" | "dynamic";
  okAt?: number;
  triedAt?: number;
}

export interface Mode22Stats {
  batching: "on" | "off" | "untested";
  msPerRequest?: number;
  fullRefreshMs?: number;
}

/**
 * Walks a batched positive reply `62 (hi lo data...)...` using the known sizes and checking each echo.
 * Returns the data per DID that parsed, in request order, stopping at the first mismatch.
 */
export function parseMode22Batch(raw: string, wanted: { did: number; size: number }[], sentCommand?: string): Map<number, number[]> {
  let best = new Map<number, number[]>();
  for (const extended of [false, true]) {
    for (const m of extractMessages(raw, { sentCommand, extended }).messages) {
      if (!m.complete) continue;
      const b = m.bytes;
      for (let start = 0; start <= 3; start++) {
        if (b[start] !== 0x62) continue;
        const got = new Map<number, number[]>();
        let pos = start + 1;
        for (const w of wanted) {
          if (b[pos] !== (w.did >> 8) || b[pos + 1] !== (w.did & 0xff) || pos + 2 + w.size > b.length) break;
          got.set(w.did, b.slice(pos + 2, pos + 2 + w.size));
          pos += 2 + w.size;
        }
        if (got.size > best.size) best = got;
      }
    }
  }
  return best;
}

export interface Mode22IO {
  writeAndRead(command: string, timeoutMs?: number): Promise<string>;
}

export interface StepOptions {
  protocol?: string;
  forceAll?: boolean;
  /** A trip is recording: the raw-screen-only DIDs are polled slowly too, one extra batch per step. */
  trip?: boolean;
  now?: number;
}

const MAX_SENDS = 3;
const compact = (s: string) => s.replace(/[\r\n]+/g, " ").replace(/>/g, "").trim().slice(0, 120);

export class Mode22Session {
  /** The addressing the DME answered on. */
  worked?: Mode22Addressing;
  status: Mode22Status = { state: "idle" };
  lastError?: string;
  results = new Map<string, Mode22Result>();
  private prepared = false;
  private header?: string;
  private lastDme1003 = 0;
  private lastDiscover = -Infinity;
  private lastAttempt = new Map<string, number>();
  private fails = new Map<string, number>();
  private badAdapter = new Map<Mode22Addressing, Mode22Status>();
  private lastNrc?: number;
  /** Why the 2C request was refused (`7F 2C xx` or `?`); once set, 2C is not sent again this session. */
  dynamicRefused?: string;
  /** Called for every successful read, with the decoded table value and payload bytes. */
  onRead?: (r: { ts: number; did: number; value: number; raw: string }) => void;
  /** Whether 1003 is needed: false once 4402 answered without it. */
  private needs1003 = false;
  private batchOk?: boolean;
  private batchBroken = false;
  private msPerRequest?: number;
  private fullRefreshMs?: number;
  private cycleStart = 0;
  private seen = new Set<string>();

  constructor(
    readonly key: string,
    private delay: (ms: number) => Promise<void> = (ms) => new Promise((r) => setTimeout(r, ms)),
    private dynamicEnabled = DYNAMIC_FALLBACK_ENABLED
  ) {}

  private async send(io: Mode22IO, cmd: string, timeout = 3000): Promise<string> {
    const t0 = Date.now();
    const text = await io.writeAndRead(cmd, timeout).catch(() => "NO DATA");
    if (/^22/.test(cmd)) {
      const ms = Date.now() - t0;
      this.msPerRequest = this.msPerRequest == null ? ms : Math.round(this.msPerRequest * 0.8 + ms * 0.2);
    }
    return text;
  }

  /** Speed figures for the raw screen. */
  stats(): Mode22Stats {
    return { batching: this.batchOk === true ? "on" : this.batchBroken ? "off" : "untested", msPerRequest: this.msPerRequest, fullRefreshMs: this.fullRefreshMs };
  }

  private async prepare(io: Mode22IO): Promise<void> {
    if (this.prepared) return;
    this.prepared = true;
    const dpn = (await this.send(io, "ATDPN")).toUpperCase().replace(/[^0-9A-F]/g, "");
    if (!/[67A]/.test(dpn)) await this.send(io, "ATSP6");
    for (const c of ["ATAL", "ATE0", "ATH0", "ATAR"]) await this.send(io, c);
  }

  /** Latest good table value of another DID, for derived values. */
  private val = (did: number): number | undefined => {
    const d = ALL_DEFS.find((x) => x.did === did);
    return d ? this.results.get(d.id)?.value : undefined;
  };

  /** Direct `22 hi lo`, with `7F 22 78` (still working) asked again a few times. */
  private async direct(io: Mode22IO, d: Mode22Def): Promise<{ reply: Mode22Reply; text: string }> {
    const cmd = mode22Request(d.did);
    let reply: Mode22Reply = { kind: "noData" };
    let text = "";
    for (let i = 0; i < MAX_SENDS; i++) {
      text = await this.send(io, cmd, 3500);
      reply = parseMode22Reply(text, d.did, cmd);
      if (reply.kind !== "pending") break;
      await this.delay(300);
    }
    return { reply, text };
  }

  /** Reads one DID through dynamic identifier F300. Only after a negative direct reply. */
  private async dynamic(io: Mode22IO, d: Mode22Def): Promise<{ reply: Mode22Reply; text: string } | undefined> {
    const hex = (n: number) => n.toString(16).toUpperCase().padStart(2, "0");
    for (const cmd of ["2C03F300", `2C01F300${hex(d.did >> 8)}${hex(d.did & 0xff)}01${hex(d.size)}`]) {
      const text = (await this.send(io, cmd, 3500)).toUpperCase().replace(/[\r\n>]+/g, " ");
      const neg = /7F\s*2C\s*([0-9A-F]{2})/.exec(text);
      if (neg || text.includes("?")) {
        this.dynamicRefused = neg ? `7F 2C ${neg[1]}` : "?";
        return undefined;
      }
    }
    const text = await this.send(io, "22F300", 3500);
    const reply = parseMode22Reply(text, 0xf300, "22F300");
    return { reply: reply.kind === "value" ? { kind: "value", bytes: reply.bytes.slice(0, d.size) } : reply, text };
  }

  /** One DID: direct first; a negative answer (not no-data) may be retried via the dynamic identifier. */
  private async request(io: Mode22IO, d: Mode22Def, header: string, now: number, patch: Partial<VehicleSnapshot>): Promise<Mode22Reply> {
    let { reply, text } = await this.direct(io, d);
    let method: "direct" | "dynamic" = "direct";
    if (reply.kind === "negative" && this.dynamicEnabled && !this.dynamicRefused) {
      const dyn = await this.dynamic(io, d);
      if (dyn && dyn.reply.kind === "value") {
        ({ reply, text } = dyn);
        method = "dynamic";
      }
    }
    this.record(d, reply, text, method, header, now, patch);
    return reply;
  }

  private record(d: Mode22Def, reply: Mode22Reply, text: string, method: "direct" | "dynamic", header: string, now: number, patch: Partial<VehicleSnapshot>): void {
    this.lastAttempt.set(d.id, now);
    this.seen.add(d.id);
    const prev = this.results.get(d.id);
    const r: Mode22Result = { ...prev, state: "waiting", rawText: compact(text), header, triedAt: now };
    delete r.nrc;
    if (reply.kind === "value") {
      const value = d.decode(reply.bytes);
      r.raw = reply.bytes;
      if (value != null) {
        r.state = "ok";
        r.value = value;
        r.okAt = now;
        r.method = method;
      } else r.state = "error";
    } else if (reply.kind === "negative") {
      r.state = "negative";
      r.nrc = reply.nrc;
      this.lastNrc = reply.nrc;
    } else r.state = reply.kind === "noData" || reply.kind === "pending" ? "noData" : "error";
    this.results.set(d.id, r);
    const ok = r.state === "ok";
    this.fails.set(d.id, ok ? 0 : (this.fails.get(d.id) ?? 0) + 1);
    this.lastError = ok ? undefined : `${mode22Request(d.did)}: ${r.state}${r.nrc != null ? ` ${r.nrc.toString(16)}` : ""} ${r.rawText}`;
    if (ok) {
      this.onRead?.({ ts: Date.now(), did: d.did, value: r.value!, raw: (r.raw ?? []).map((b) => b.toString(16).toUpperCase().padStart(2, "0")).join("") });
    }
    if (ok && d.key) {
      const v = d.toSnapshot ? d.toSnapshot(r.value!, this.val) : r.value;
      if (v != null) patch[d.key] = v;
    }
  }

  /** Tries each addressing on 4402, first without 1003; only if that is silent, with 1003 (then kept fresh). */
  private async discover(io: Mode22IO, plan: Mode22Addressing[], protocol: string | undefined, now: number, patch: Partial<VehicleSnapshot>): Promise<void> {
    this.lastDiscover = now;
    const oil = ALL_DEFS.find((d) => d.did === 0x4402)!;
    for (const addr of plan) {
      if (this.badAdapter.has(addr)) continue;
      if (addr === "bmwExt" && protocol && protocol !== "6") {
        this.badAdapter.set(addr, { state: "protocol", addressing: addr });
        continue;
      }
      try {
        let refused = false;
        for (const cmd of setupCommands(addr)) {
          if ((await this.send(io, cmd)).includes("?")) {
            refused = true; // a clone without ATCEA / ATFC*: fall back to the next addressing
            break;
          }
        }
        if (refused) {
          this.badAdapter.set(addr, { state: "adapterUnsupported", addressing: addr });
          continue;
        }
        this.header = headerOf(addr);
        for (const with1003 of [false, true]) {
          if (with1003) {
            await this.send(io, "1003");
            this.lastDme1003 = now;
          }
          await this.request(io, oil, headerOf(addr), now, patch);
          if (this.results.get(oil.id)?.state === "ok") {
            this.needs1003 = with1003;
            this.worked = addr;
            this.status = { state: "ok", addressing: addr };
            return;
          }
        }
      } finally {
        // Functional 7DF is the normal Mode 01 header: nothing to undo there.
        if (addr !== "functional") {
          for (const cmd of restoreCommands(addr)) await this.send(io, cmd);
          this.header = "7DF";
        }
      }
    }
    this.status = this.failureStatus();
  }

  private failureStatus(): Mode22Status {
    if (this.lastNrc != null) return { state: "negative", nrc: this.lastNrc };
    const bad = [...this.badAdapter.values()];
    if (bad.length > 0) return bad[bad.length - 1]!;
    return { state: "noReply" };
  }

  private due(d: Mode22Def, now: number, forceAll: boolean): boolean {
    if (forceAll) return true;
    if (!d.poll) return false;
    const last = this.lastAttempt.get(d.id);
    if (last == null) return true;
    const healthy = this.results.get(d.id)?.okAt != null && (this.fails.get(d.id) ?? 0) < 3;
    return now - last >= (healthy ? TIER_MS[d.tier] : RETRY_MS);
  }

  /** Groups candidates (most overdue first) into at most `budget` requests: up to `per` DIDs each, unverified ones alone. */
  private pack(list: Mode22Def[], budget: number, per: number): Mode22Def[][] {
    const out: Mode22Def[][] = [];
    let open: Mode22Def[] | undefined;
    for (const d of list) {
      if (d.single) {
        if (out.length >= budget) continue;
        out.push([d]);
      } else {
        if (!open || open.length >= per) {
          if (out.length >= budget) continue;
          open = [];
          out.push(open);
        }
        open.push(d);
      }
    }
    return out;
  }

  /** Trip-time polling of the raw-only DIDs: each at most every 15 s (30 s once it keeps failing). */
  private dueSlow(d: Mode22Def, now: number): boolean {
    const last = this.lastAttempt.get(d.id);
    if (last == null) return true;
    return now - last >= ((this.fails.get(d.id) ?? 0) < 3 ? TRIP_SLOW_MS : RETRY_MS);
  }

  /** Reads several DIDs in one `22 hi lo hi lo ...`; a failed batch is re-read one DID at a time. */
  private async readBatch(io: Mode22IO, batch: Mode22Def[], header: string, now: number, patch: Partial<VehicleSnapshot>): Promise<void> {
    if (batch.length === 1 || this.batchBroken || batch.some((d) => d.single)) {
      for (const d of batch) await this.request(io, d, header, now, patch);
      return;
    }
    const cmd = "22" + batch.map((d) => d.did.toString(16).toUpperCase().padStart(4, "0")).join("");
    let text = "";
    for (let i = 0; i < MAX_SENDS; i++) {
      text = await this.send(io, cmd, 3500);
      if (parseMode22Reply(text, batch[0]!.did, cmd).kind !== "pending") break;
      await this.delay(300);
    }
    const got = parseMode22Batch(text, batch, cmd);
    const missed: Mode22Def[] = [];
    for (const d of batch) {
      const bytes = got.get(d.did);
      if (bytes) this.record(d, { kind: "value", bytes }, text, "direct", header, now, patch);
      else missed.push(d);
    }
    if (missed.length === 0) {
      this.batchOk = true;
      return;
    }
    // Rejected, short or unparsable. Never blame the individual DIDs for it: ask each one by itself.
    for (const d of missed) await this.request(io, d, header, now, patch);
    // Batching is only judged broken when every one of those DIDs answers fine on its own;
    // otherwise a genuinely refused DID could be the reason and the verdict stays open.
    if (this.batchOk !== true && missed.every((d) => this.results.get(d.id)?.state === "ok")) this.batchBroken = true;
  }

  /**
   * One poll step: up to 2 batched requests of 3 DIDs (4 when `forceAll`) so Mode 01 stays live.
   * Returns only the values it read. On the functional path it sends no AT commands at all.
   */
  async step(io: Mode22IO, defs: Mode22Def[], plan: Mode22Addressing[], opts: StepOptions = {}): Promise<Partial<VehicleSnapshot>> {
    const now = opts.now ?? Date.now();
    const forceAll = !!opts.forceAll;
    const patch: Partial<VehicleSnapshot> = {};
    await this.prepare(io);
    const worked = this.worked;
    if (!worked) {
      if (now - this.lastDiscover >= (forceAll ? MIN_DISCOVER_GAP_MS : REDISCOVER_MS)) {
        await this.discover(io, plan, opts.protocol, now, patch);
      }
      return patch;
    }
    const perRequest = this.batchBroken ? 1 : 3;
    const todo = defs
      .filter((d) => this.due(d, now, forceAll))
      .sort((a, b) => (this.lastAttempt.get(a.id) ?? 0) - (this.lastAttempt.get(b.id) ?? 0));
    // On a trip the other DIDs ride along slowly: at most one extra batched request per step.
    const extra = opts.trip && !forceAll
      ? defs
          .filter((d) => !d.poll && this.dueSlow(d, now))
          .sort((a, b) => (this.lastAttempt.get(a.id) ?? 0) - (this.lastAttempt.get(b.id) ?? 0))
      : [];
    if (todo.length === 0 && extra.length === 0) return patch;
    const header = headerOf(worked);
    let restore = false;
    try {
      if (this.header !== header) {
        for (const cmd of setupCommands(worked)) await this.send(io, cmd);
        this.header = header;
      }
      if (worked !== "functional") restore = true;
      if (this.needs1003 && now - this.lastDme1003 > 4000) {
        this.lastDme1003 = now;
        await this.send(io, "1003");
      }
      if (this.seen.size === 0) this.cycleStart = Date.now();
      for (const batch of this.pack(todo, forceAll ? 4 : 2, perRequest)) await this.readBatch(io, batch, header, now, patch);
      for (const batch of this.pack(extra, 1, perRequest)) await this.readBatch(io, batch, header, now, patch);
      if (forceAll && defs.every((d) => this.seen.has(d.id))) {
        this.fullRefreshMs = Date.now() - this.cycleStart;
        this.seen.clear();
      }
      const anyOk = defs.some((d) => this.results.get(d.id)?.okAt != null && now - this.results.get(d.id)!.okAt! < RETRY_MS * 2);
      this.status = anyOk ? { state: "ok", addressing: this.worked } : this.failureStatus();
      if (!anyOk) this.worked = undefined; // nothing answers any more: rediscover
      return patch;
    } finally {
      if (restore) {
        for (const cmd of restoreCommands(worked)) await this.send(io, cmd);
        this.header = "7DF";
      }
    }
  }
}
