import {
  DYNAMIC_FALLBACK_ENABLED,
  Mode22Session,
  parseMode22Batch,
  addressingPlan,
  mode22Defs,
  parseMode22Reply,
  restoreCommands,
  setupCommands,
} from "../mode22";
import { MockOBDTransport } from "../transports/mockTransport";
import { busKind, parseProtocol } from "../obdService";

jest.mock("react-native-ble-plx", () => ({ BleManager: class {}, State: {} }));

describe("parseMode22Reply", () => {
  test("plain and headered replies", () => {
    expect(parseMode22Reply("62 D3 B0 82\r>", 0xd3b0)).toEqual({ kind: "value", bytes: [0x82] });
    expect(parseMode22Reply("7E8 04 62 D3 B0 82\r>", 0xd3b0)).toEqual({ kind: "value", bytes: [0x82] });
  });

  test("replies carrying the extended-address byte", () => {
    expect(parseMode22Reply("612 F1 04 62 D3 B0 82\r>", 0xd3b0)).toEqual({ kind: "value", bytes: [0x82] });
    expect(parseMode22Reply("F1 04 62 D3 B0 82\r>", 0xd3b0)).toEqual({ kind: "value", bytes: [0x82] });
    expect(parseMode22Reply("F1 04 62 D3 B0 82 00\r>", 0xd3b0).kind).toBe("value");
  });

  test("multi-frame reply", () => {
    const r = parseMode22Reply("006\r0: 62 58 6F 1E AA BB\r>", 0x586f);
    expect(r).toEqual({ kind: "value", bytes: [0x1e, 0xaa, 0xbb] });
  });

  test("a positive value from one ECU beats a refusal from another, in either order", () => {
    expect(parseMode22Reply("7F 22 31\r62 44 02 00 B8\r>", 0x4402)).toEqual({ kind: "value", bytes: [0x00, 0xb8] });
    expect(parseMode22Reply("62 44 02 00 B8\r7F 22 31\r>", 0x4402)).toEqual({ kind: "value", bytes: [0x00, 0xb8] });
    expect(parseMode22Reply("7F 22 31\r7F 22 11\r>", 0x4402)).toEqual({ kind: "negative", nrc: 0x31 });
  });

  test("a reply for another DID is not a value", () => {
    expect(parseMode22Reply("62 58 6F 1E\r>", 0xd3b0).kind).toBe("error");
  });

  test("negative and pending responses", () => {
    expect(parseMode22Reply("7F 22 31\r>", 0xd3b0)).toEqual({ kind: "negative", nrc: 0x31 });
    expect(parseMode22Reply("612 F1 03 7F 22 31\r>", 0xd3b0)).toEqual({ kind: "negative", nrc: 0x31 });
    expect(parseMode22Reply("7F 22 78\r>", 0xd3b0)).toEqual({ kind: "pending" });
  });

  test("adapter replies", () => {
    expect(parseMode22Reply("NO DATA\r>", 0xd3b0).kind).toBe("noData");
    expect(parseMode22Reply("?\r>", 0xd3b0).kind).toBe("unsupported");
    expect(parseMode22Reply("CAN ERROR\r>", 0xd3b0).kind).toBe("error");
  });
});

describe("command sequences", () => {
  test("BMW extended addressing", () => {
    expect(setupCommands("bmwExt")).toEqual(["ATSH6F1", "ATCEA12", "ATCRA612", "ATFCSH6F1", "ATFCSD12300000", "ATFCSM1"]);
    expect(restoreCommands("bmwExt")).toEqual(["ATCEA", "ATAR", "ATFCSM0", "ATSH7DF"]);
  });
  test("functional and physical addressing restore the functional header", () => {
    expect(setupCommands("functional")).toEqual(["ATSH7DF"]);
    expect(setupCommands("physical")).toEqual(["ATSH7E0"]);
    expect(restoreCommands("physical")).toEqual(["ATAR", "ATSH7DF"]);
  });
  test("plan: functional 7DF first, then physical, then extended", () => {
    expect(addressingPlan()).toEqual(["functional", "physical", "bmwExt"]);
    expect(addressingPlan("bmwExt")).toEqual(["functional", "bmwExt"]);
  });
  test("only BMW packs enable Mode 22, with all 68 definitions", () => {
    expect(mode22Defs("universal")).toEqual([]);
    expect(mode22Defs("bmwFSeries")).toHaveLength(68);
    expect(mode22Defs("bmwF30N13")).toHaveLength(68);
    expect(new Set(mode22Defs("bmwFSeries").map((d) => d.did)).size).toBe(68);
  });
  test("table decoding: sizes, signs and scaling", () => {
    const by = (did: number) => mode22Defs("bmwFSeries").find((d) => d.did === did)!;
    expect(by(0x586f).decode([0xff, 0xfe])).toBe(-2); // int
    expect(by(0x4300).decode([0xb8])).toBe(90); // unsigned char 0.75, -48
    expect(by(0x4ab4).decode([0, 0, 0x03, 0xe8])).toBeCloseTo(100, 5); // unsigned long
    expect(by(0x4205).decode([0x00])).toBeUndefined(); // too short
  });
  test("oil temperature 4402 decodes, with the one-byte fallback", () => {
    const d = mode22Defs("bmwFSeries").find((x) => x.did === 0x4402)!;
    expect(d.decode([0x00, 0xb8])).toBeCloseTo((184 * 191.25) / 255 - 48, 5);
    expect(d.decode([0x82])).toBe(90);
  });
  test("protocol number from ATDPN", () => {
    expect(parseProtocol("A6\r>")).toBe("6");
    expect(parseProtocol("6\r>")).toBe("6");
    expect(parseProtocol("A0\r>")).toBeUndefined();
    expect(busKind("6")).toBe("can");
    expect(busKind("3")).toBe("nonCan");
  });
});

function fakeAdapter(answer: (cmd: string, sent: string[], header: string) => string) {
  const sent: string[] = [];
  let header = "";
  return {
    sent,
    io: {
      writeAndRead: async (cmd: string) => {
        sent.push(cmd);
        if (cmd.startsWith("ATSH")) header = cmd.slice(4);
        return answer(cmd, sent, header);
      },
    },
  };
}
const noDelay = async () => undefined;
const defs = mode22Defs("bmwFSeries");
const oilOnly = defs.filter((d) => d.did === 0x4402);
const ok = (cmd: string) => (cmd === "ATDPN" ? "A6\r>" : cmd.startsWith("AT") ? "OK\r>" : cmd === "1003" ? "50 03\r>" : undefined);

describe("Mode22Session", () => {
  test("tries functional 7DF first, then 7E0, then extended, and remembers what worked", async () => {
    const a = fakeAdapter((cmd, _s, h) => {
      if (ok(cmd)) return ok(cmd)!;
      if (h === "6F1") return cmd === "224402" ? "612 F1 05 62 44 02 00 B8\r>" : "NO DATA\r>";
      return "NO DATA\r>";
    });
    const s = new Mode22Session("k", noDelay);
    const patch = await s.step(a.io, defs, addressingPlan(), { protocol: "6", now: 1000 });
    expect(patch.oilTempC).toBeCloseTo(90.1, 0);
    expect(s.worked).toBe("bmwExt");
    expect(s.status).toEqual({ state: "ok", addressing: "bmwExt" });
    const at = (c: string) => a.sent.indexOf(c);
    expect(at("ATSH7DF")).toBeGreaterThanOrEqual(0);
    expect(at("ATSH7DF")).toBeLessThan(at("ATSH7E0"));
    expect(at("ATSH7E0")).toBeLessThan(at("ATSH6F1"));
    expect(a.sent.slice(-2)).toEqual(["ATFCSM0", "ATSH7DF"]);
    expect(a.sent.some((c) => /^ATST/.test(c))).toBe(false);
    expect(s.results.get("m4402")).toMatchObject({ state: "ok", raw: [0, 0xb8], header: "6F1", method: "direct" });
  });

  test("a functional read needs no 1003 and adds no timing or header commands", async () => {
    const a = fakeAdapter((cmd, _s, h) => ok(cmd) ?? (h === "7DF" && cmd === "224402" ? "7F 22 31\r62 44 02 00 B8\r>" : "NO DATA\r>"));
    const s = new Mode22Session("k", noDelay);
    const patch = await s.step(a.io, oilOnly, addressingPlan(), { now: 1000 });
    expect(patch.oilTempC).toBeDefined();
    expect(s.worked).toBe("functional");
    expect(a.sent).toEqual(["ATDPN", "ATAL", "ATE0", "ATH0", "ATAR", "ATSH7DF", "224402"]);
  });

  test("normal driving polls only snapshot-mapped DIDs; the raw screen polls all", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? "62 " + cmd.slice(2, 4) + " " + cmd.slice(4) + " 00 B8\r>");
    const s = new Mode22Session("k", noDelay);
    let t = 1000;
    for (let i = 0; i < 40; i++) await s.step(a.io, defs, addressingPlan(), { now: (t += 600) });
    expect(s.results.has("m4402")).toBe(true);
    expect(s.results.has("m4425")).toBe(false);
    for (let i = 0; i < 20; i++) await s.step(a.io, defs, addressingPlan(), { now: (t += 600), forceAll: true });
    expect(s.results.has("m4425")).toBe(true);
    expect(s.results.get("m4436")).toMatchObject({ state: "ok", method: "direct" });
  });

  test("boost is derived from 4205 minus ambient 4201 and only once both are known", async () => {
    const a = fakeAdapter((cmd) =>
      ok(cmd) ?? (cmd === "224402" ? "62 44 02 00 B8\r>" : cmd === "224201" ? "62 42 01 6F 00\r>" : cmd === "224205" ? "62 42 05 7F 00\r>" : "NO DATA\r>")
    );
    const s = new Mode22Session("k", noDelay);
    const both = defs.filter((d) => [0x4402, 0x4201, 0x4205].includes(d.did));
    let patch: Record<string, number | undefined> = {};
    for (let i = 0; i < 8; i++) patch = { ...patch, ...(await s.step(a.io, both, ["functional"], { now: 1000 + i * 600 })) };
    // 4205 = 0x7F00*0.078125 = 2540 hPa, 4201 = 0x6F00*0.0390625 = 1110 hPa -> (2540-1110)/10 kPa
    expect(patch.boostActualKpa).toBeCloseTo(143, 3);
  });

  test("dynamic-ID fallback (when enabled) is used only after a negative reply and remembered", async () => {
    const a = fakeAdapter((cmd) => {
      if (ok(cmd)) return ok(cmd)!;
      if (cmd === "224402") return "62 44 02 00 B8\r>";
      if (cmd === "225862") return "7F 22 31\r>";
      if (cmd === "22F300") return "62 F3 00 03 E8\r>";
      if (cmd.startsWith("2C")) return "6C 01 F3 00\r>";
      return "NO DATA\r>";
    });
    const s = new Mode22Session("k", noDelay, true);
    const two = defs.filter((d) => d.did === 0x4402 || d.did === 0x5862);
    await s.step(a.io, two, ["functional"], { now: 1000 });
    await s.step(a.io, two, ["functional"], { now: 1500, forceAll: true });
    expect(s.results.get("m5862")).toMatchObject({ state: "ok", method: "dynamic", value: 100 });
    expect(a.sent).toContain("2C03F300");
    expect(a.sent).toContain("2C01F300586201" + "02");
    // no-data DIDs never go through 2C
    expect(a.sent.filter((c) => c.startsWith("2C"))).toHaveLength(2);
  });

  test("a refused 2C request is remembered and not sent again", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? (cmd === "224402" ? "62 44 02 00 B8\r>" : cmd.startsWith("2C") ? "7F 2C 31\r>" : "7F 22 31\r>"));
    const s = new Mode22Session("k", noDelay, true);
    const two = defs.filter((d) => d.did === 0x4402 || d.did === 0x5862 || d.did === 0x4436);
    for (let i = 0; i < 4; i++) await s.step(a.io, two, ["functional"], { now: 1000 + i * 500, forceAll: true });
    expect(s.dynamicRefused).toBe("7F 2C 31");
    expect(a.sent.filter((c) => c.startsWith("2C"))).toHaveLength(1);
  });

  test("the dynamic fallback is off by default", () => {
    expect(DYNAMIC_FALLBACK_ENABLED).toBe(false);
  });

  test("response pending is waited for, not treated as failure", async () => {
    let n = 0;
    const a = fakeAdapter((cmd) => ok(cmd) ?? (cmd === "224402" && n++ < 2 ? "7F 22 78\r>" : "62 44 02 00 B8\r>"));
    const s = new Mode22Session("k", noDelay);
    const patch = await s.step(a.io, oilOnly, ["functional"], { now: 1000 });
    expect(patch.oilTempC).toBeDefined();
    expect(a.sent.filter((c) => c === "224402")).toHaveLength(3);
  });

  test("a clone that rejects ATCEA is skipped and the header is still restored", async () => {
    const a = fakeAdapter((cmd) => (cmd === "ATCEA12" ? "?\r>" : ok(cmd) ?? "NO DATA\r>"));
    const s = new Mode22Session("k", noDelay);
    await s.step(a.io, defs, addressingPlan(), { protocol: "6", now: 1000 });
    expect(s.status.state).toBe("adapterUnsupported");
    expect(a.sent.indexOf("ATCEA12")).toBeLessThan(a.sent.lastIndexOf("ATSH7DF"));
  });

  test("extended addressing is not tried off 11-bit CAN", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? "NO DATA\r>");
    const s = new Mode22Session("k", noDelay);
    for (let i = 0; i < 5; i++) await s.step(a.io, defs, addressingPlan(), { protocol: "7", now: 1000 + i * 13_000 });
    expect(a.sent).not.toContain("ATSH6F1");
  });

  test("never gives up: rediscovers every 12 s while nothing answers", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? "NO DATA\r>");
    const s = new Mode22Session("k", noDelay);
    await s.step(a.io, defs, ["functional"], { now: 1000 });
    const first = a.sent.filter((c) => c === "224402").length;
    await s.step(a.io, defs, ["functional"], { now: 5000 });
    expect(a.sent.filter((c) => c === "224402")).toHaveLength(first);
    await s.step(a.io, defs, ["functional"], { now: 13_500 });
    expect(a.sent.filter((c) => c === "224402")).toHaveLength(first + 2); // without and with 1003
    expect(s.status.state).toBe("noReply");
  });

  test("a DID that stops answering is asked again slowly, and picked up when it returns", async () => {
    let live = true;
    const a = fakeAdapter((cmd) => ok(cmd) ?? (cmd === "224402" && live ? "62 44 02 00 B8\r>" : "NO DATA\r>"));
    const s = new Mode22Session("k", noDelay);
    const one = oilOnly.slice(0, 1);
    await s.step(a.io, one, ["functional"], { now: 1000 });
    live = false;
    for (let t = 3000; t <= 20_000; t += 500) await s.step(a.io, one, ["functional"], { now: t });
    const asked = a.sent.filter((c) => c === "224402").length;
    expect(asked).toBeLessThan(12);
    live = true;
    await s.step(a.io, one, ["functional"], { now: 60_000 });
    expect(s.results.get("m4402")?.state).toBe("ok");
  });

  test("negative responses are recorded with their code and retried later, not disabled", async () => {
    const a = fakeAdapter((cmd, _s, h) => ok(cmd) ?? (cmd === "224402" ? "62 44 02 00 B8\r>" : cmd === "2258EF" ? "7F 22 31\r>" : "NO DATA\r>"));
    const s = new Mode22Session("k", noDelay);
    const boost = defs.filter((d) => d.did === 0x58ef || d.did === 0x4402);
    await s.step(a.io, boost, ["functional"], { now: 1000 });
    await s.step(a.io, boost, ["functional"], { now: 1100 });
    expect(s.results.get("m58EF")).toMatchObject({ state: "negative", nrc: 0x31 });
    const n = a.sent.filter((c) => c === "2258EF").length;
    await s.step(a.io, boost, ["functional"], { now: 40_000 });
    expect(a.sent.filter((c) => c === "2258EF").length).toBe(n + 1);
  });
});

describe("batched requests", () => {
  const by = (did: number) => defs.find((d) => d.did === did)!;
  const wanted = [{ did: 0x4402, size: 2 }, { did: 0x4300, size: 1 }, { did: 0x4205, size: 2 }];

  test("a reply is walked with the known sizes, single frame and ELM multi-line", () => {
    const single = parseMode22Batch("62 44 02 00 B8 43 00 7A\r>", wanted.slice(0, 2));
    expect([...single.entries()]).toEqual([[0x4402, [0, 0xb8]], [0x4300, [0x7a]]]);
    const multi = parseMode22Batch("00C\r0: 62 44 02 00 B8 43\r1: 00 7A 42 05 7F 00\r>", wanted);
    expect([...multi.entries()]).toEqual([[0x4402, [0, 0xb8]], [0x4300, [0x7a]], [0x4205, [0x7f, 0]]]);
    expect(parseMode22Batch("7F 22 13\r>", wanted).size).toBe(0);
    expect(parseMode22Batch("62 44 02 00 B8 99 99 7A\r>", wanted).size).toBe(1); // wrong echo stops the walk
  });

  test("three due DIDs go out in one request with no AT commands", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? (cmd === "224402" ? "62 44 02 00 B8\r>" : cmd === "2243004402" ? "NO DATA\r>" : "62 43 00 7A 42 05 7F 00 44 02 00 B8\r>"));
    const s = new Mode22Session("k", noDelay);
    const three = [by(0x4402), by(0x4300), by(0x4205)];
    await s.step(a.io, three, ["functional"], { now: 1000 }); // discovery
    a.sent.length = 0;
    await s.step(a.io, three, ["functional"], { now: 3000 });
    expect(a.sent.some((c) => c.startsWith("AT"))).toBe(false);
    expect(a.sent).toEqual(["22430042054402"]); // most overdue first
    expect(s.results.get("m4300")).toMatchObject({ state: "ok", value: 0.75 * 0x7a - 48 });
    expect(s.stats().batching).toBe("on");
  });

  test("a rejected batch falls back to single requests for the session and blames no DID", async () => {
    const a = fakeAdapter((cmd) => {
      if (ok(cmd)) return ok(cmd)!;
      if (cmd.length > 6) return "7F 22 13\r>";
      return cmd === "224402" ? "62 44 02 00 B8\r>" : cmd === "224300" ? "62 43 00 7A\r>" : "62 42 05 7F 00\r>";
    });
    const s = new Mode22Session("k", noDelay);
    const three = [by(0x4402), by(0x4300), by(0x4205)];
    await s.step(a.io, three, ["functional"], { now: 1000 });
    await s.step(a.io, three, ["functional"], { now: 1100 });
    expect(s.stats().batching).toBe("off");
    for (const id of ["m4402", "m4300", "m4205"]) expect(s.results.get(id)?.state).toBe("ok");
    a.sent.length = 0;
    await s.step(a.io, three, ["functional"], { now: 1100 + 5000 });
    expect(a.sent.every((c) => c.length === 6)).toBe(true);
  });

  test("1003 is only sent, and then refreshed every 4 s, when 4402 is silent without it", async () => {
    let session = false;
    const a = fakeAdapter((cmd) => (cmd === "1003" ? ((session = true), "50 03\r>") : ok(cmd) ?? (cmd === "224402" && session ? "62 44 02 00 B8\r>" : "NO DATA\r>")));
    const s = new Mode22Session("k", noDelay);
    await s.step(a.io, defs, ["functional"], { now: 1000 });
    expect(a.sent.filter((c) => c === "1003")).toHaveLength(1);
    await s.step(a.io, defs, ["functional"], { now: 3000 });
    expect(a.sent.filter((c) => c === "1003")).toHaveLength(1);
    await s.step(a.io, defs, ["functional"], { now: 6000 });
    expect(a.sent.filter((c) => c === "1003")).toHaveLength(2);
  });

  test("with the mock ECU: batches work, and a mock that rejects them is handled", async () => {
    for (const reject of [false, true]) {
      const mock = new MockOBDTransport();
      mock.rejectBatches = reject;
      mock.refusedDids = new Set([0x4436, 0x5862, 0x4a6c, 0x4b23]);
      const s = new Mode22Session("k", noDelay);
      const io = { writeAndRead: (c: string) => mock.writeAndRead(c) };
      let t = 1000;
      for (let i = 0; i < 12; i++) await s.step(io, defs, addressingPlan(), { now: (t += 600), forceAll: true });
      expect(s.stats().batching).toBe(reject ? "off" : "on");
      expect(s.results.get("m4300")?.state).toBe("ok");
      expect(s.results.get("m4205")?.state).toBe("ok");
      expect(s.results.get("m4436")?.state).toBe("negative"); // refused by the mock, singly, not by the batch
    }
  });
});

describe("trip recording hooks", () => {
  test("onRead fires for every good read with the decoded value and payload hex", async () => {
    const a = fakeAdapter((cmd) => ok(cmd) ?? "62 44 02 00 B8\r>");
    const s = new Mode22Session("k", noDelay);
    const seen: Array<{ did: number; value: number; raw: string }> = [];
    s.onRead = (r) => seen.push(r);
    await s.step(a.io, defs.filter((d) => d.did === 0x4402), ["functional"], { now: 1000 });
    expect(seen[0]).toMatchObject({ did: 0x4402, raw: "00B8" });
    expect(seen[0]!.value).toBeCloseTo(90, 5);
  });

  test("on a trip the raw-only DIDs are polled too, one extra batch per step", async () => {
    const b = fakeAdapter((cmd) => {
      if (ok(cmd)) return ok(cmd)!;
      const dids = (cmd.slice(2).match(/.{4}/g) ?? []).map((h) => parseInt(h, 16));
      const body = dids.map((d) => {
        const size = defs.find((x) => x.did === d)!.size;
        return `${(d >> 8).toString(16).padStart(2, "0")} ${(d & 255).toString(16).padStart(2, "0")} ${d === 0x4402 ? "00 B8" : Array(size).fill("10").join(" ")}`;
      });
      return `62 ${body.join(" ")}\r>`.toUpperCase();
    });
    const s = new Mode22Session("k", noDelay);
    await s.step(b.io, defs, ["functional"], { now: 1000 });
    let perStep = 0;
    for (let t = 2000; t < 60_000; t += 700) {
      b.sent.length = 0;
      await s.step(b.io, defs, ["functional"], { now: t, trip: true });
      perStep = Math.max(perStep, b.sent.filter((c) => /^22/.test(c)).length);
    }
    expect(s.results.get("m4425")?.state).toBe("ok"); // a raw-only DID was read during the trip
    expect(s.results.size).toBe(68);
    expect(perStep).toBeLessThanOrEqual(3); // 2 mapped batches + 1 extra
  });
});

describe("experimental oil-level DIDs", () => {
  test("are always requested alone, and a refusal does not disturb batching", async () => {
    const exp = new Set(defs.filter((d) => d.single).map((d) => d.did.toString(16).toUpperCase().padStart(4, "0")));
    expect(exp.size).toBe(8);
    const a = fakeAdapter((cmd) => {
      if (ok(cmd)) return ok(cmd)!;
      const dids = cmd.slice(2).match(/.{4}/g) ?? [];
      if (dids.some((d) => exp.has(d))) return "7F 22 31\r>";
      return "62 " + dids.map((h) => `${h.slice(0, 2)} ${h.slice(2)} ${defs.find((d) => d.did === parseInt(h, 16))!.size === 2 ? "00 B8" : "5A"}`).join(" ") + "\r>";
    });
    const s = new Mode22Session("k", noDelay);
    for (let i = 0; i < 25; i++) await s.step(a.io, defs, ["functional"], { now: 1000 + i * 600, forceAll: true });
    for (const c of a.sent.filter((c) => /^22/.test(c))) {
      const dids = c.slice(2).match(/.{4}/g) ?? [];
      if (dids.some((d) => exp.has(d))) expect(dids).toHaveLength(1);
    }
    expect(s.stats().batching).toBe("on");
    expect(s.results.get("m5811")?.state).toBe("ok");
    expect(s.results.get("m4409")?.state).toBe("negative");
  });
});
