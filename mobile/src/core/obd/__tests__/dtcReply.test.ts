import { parseDTCReply, type DTCReadResult } from "../obdFrameParser";

const codes = (r: DTCReadResult) => (r.ok ? r.codes.map((c) => c.code) : `failed:${r.reason}`);
const stored = (raw: string, protocol?: "can" | "nonCan") => codes(parseDTCReply(raw, "stored", { protocol }));

describe("parseDTCReply: phantom codes", () => {
  test("status text contributes nothing", () => {
    for (const text of ["SEARCHING...", "BUS INIT: OK", "CAN ERROR", "STOPPED", "BUFFER FULL", "UNABLE TO CONNECT", "?"]) {
      const r = parseDTCReply(`${text}\r>`, "stored");
      expect(r.ok).toBe(false);
    }
  });

  test("status text before real data is dropped", () => {
    expect(stored("SEARCHING...\rBUS INIT: OK\r43 01 01 33 00 00 00\r>", "can")).toEqual(["P0133"]);
  });

  test("two ECUs answering 43 00 give no code (was P0043)", () => {
    expect(stored("43 00\r43 00\r>")).toEqual([]);
    expect(stored("7E8 02 43 00\r7E9 02 43 00\r>")).toEqual([]);
  });

  test("non-CAN lines of 43 00... give no code (was C0300)", () => {
    const raw = "43 00 00 00 00 00 00\r43 00 00 00 00 00 00\r>";
    expect(stored(raw, "nonCan")).toEqual([]);
    expect(stored(raw)).toEqual([]);
  });

  test("negative responses are failures, never codes (was C3F0A)", () => {
    expect(parseDTCReply("7F 03 12\r>", "stored")).toEqual({ ok: false, reason: "negative" });
    expect(stored("7E8 03 7F 03 12\r>")).toBe("failed:negative");
  });

  test("unsupported optional services read as none", () => {
    expect(parseDTCReply("7F 0A 11\r>", "permanent")).toEqual({ ok: true, ecus: 0, codes: [] });
    expect(parseDTCReply("NO DATA\r>", "pending")).toEqual({ ok: true, ecus: 0, codes: [] });
  });

  test("NO DATA to service 03 is a failed read, not a clean car", () => {
    expect(parseDTCReply("NO DATA\r>", "stored")).toEqual({ ok: false, reason: "noData" });
  });

  test("a 43 data byte inside a pending reply does not shift the start", () => {
    const r = parseDTCReply("47 01 01 43 00 00 00\r>", "pending", { protocol: "can" });
    expect(codes(r)).toEqual(["P0143"]);
    // the reply byte of another service is not accepted
    expect(parseDTCReply("43 01 01 33\r>", "pending")).toEqual({ ok: false, reason: "unparseable" });
  });

  test("padding after the declared payload becomes no codes (was U2AAA)", () => {
    expect(stored("43 01 01 33 AA AA AA\r>", "can")).toEqual(["P0133"]);
    expect(stored("43 00 AA AA AA AA AA\r>", "can")).toEqual([]);
    expect(stored("43 00 55 55 55 55 55\r>")).toEqual([]);
  });

  test("echo of the command is ignored", () => {
    const r = parseDTCReply("03\r43 00\r>", "stored", { sentCommand: "03" });
    expect(r).toEqual({ ok: true, ecus: 1, codes: [] });
  });
});

describe("parseDTCReply: real codes", () => {
  test("CAN single frame uses the count byte", () => {
    expect(stored("43 02 01 33 03 01 00\r>", "can")).toEqual(["P0133", "P0301"]);
  });

  test("count is never exceeded", () => {
    expect(stored("43 01 01 33 03 01 00\r>", "can")).toEqual(["P0133"]);
  });

  test("a CAN reply shorter than its count fails", () => {
    expect(stored("43 03 01 33\r>", "can")).toBe("failed:unparseable");
  });

  test("non-CAN: three codes per frame, zero padded, no count", () => {
    expect(stored("43 01 33 03 01 00 00\r>", "nonCan")).toEqual(["P0133", "P0301"]);
    expect(stored("43 01 71 00 00 00 00\r>")).toEqual(["P0171"]);
  });

  test("non-CAN: several lines, each with its own 43", () => {
    const raw = "43 01 33 03 01 04 20\r43 01 71 00 00 00 00\r>";
    expect(stored(raw, "nonCan")).toEqual(["P0133", "P0301", "P0420", "P0171"]);
  });

  test("ambiguous shape settles on the plausible reading", () => {
    expect(stored("43 01 01 33 00 00 00\r>")).toEqual(["P0133"]);
    expect(stored("43 01 71 03 00 00 00\r>")).toEqual(["P0171", "P0300"]);
  });

  test("letters map to P, C, B, U", () => {
    expect(stored("43 04 01 33 41 23 81 23 C1 23\r>", "can")).toEqual(["P0133", "C0123", "B0123", "U0123"]);
  });

  test("with 11-bit headers", () => {
    expect(stored("7E8 06 43 01 01 33 00 00\r>")).toEqual(["P0133"]);
  });

  test("with a 29-bit header", () => {
    expect(stored("18DAF110 06 43 01 01 33 00 00\r>")).toEqual(["P0133"]);
  });

  test("with headers and no spaces", () => {
    expect(stored("7E806430101330000\r>")).toEqual(["P0133"]);
  });

  test("with 3-byte non-CAN headers and a checksum", () => {
    expect(stored("48 6B 10 43 01 33 00 00 00 00 CC\r>", "nonCan")).toEqual(["P0133"]);
  });

  test("ELM multi-frame with a length line and indexes, more than three codes", () => {
    const raw = "00A\r0: 43 04 01 33\r1: 01 34 01 35 01 36 00\r>";
    expect(stored(raw)).toEqual(["P0133", "P0134", "P0135", "P0136"]);
  });

  test("multi-frame honours the declared length and drops padding", () => {
    const raw = "008\r0: 43 03 01 33\r1: 01 34 01 35 AA AA AA\r>";
    expect(stored(raw)).toEqual(["P0133", "P0134", "P0135"]);
  });

  test("multi-frame shorter than declared is not trusted", () => {
    expect(stored("00A\r0: 43 04 01 33\r>")).toBe("failed:unparseable");
  });

  test("raw ISO-TP frames with headers", () => {
    const raw = "7E8 10 0A 43 04 01 33 01\r7E8 21 34 01 35 01 36 00\r>";
    expect(stored(raw)).toEqual(["P0133", "P0134", "P0135", "P0136"]);
  });

  test("two ECUs with different codes are merged and de-duplicated", () => {
    const raw = "7E8 06 43 02 01 33 03 01\r7E9 04 43 01 01 33\r>";
    expect(stored(raw)).toEqual(["P0133", "P0301"]);
    expect(stored("43 01 01 33 00 00 00\r43 01 C1 00 00 00 00\r>", "can")).toEqual(["P0133", "U0100"]);
  });

  test("one ECU answering and another refusing still reports the first", () => {
    expect(stored("7E8 04 43 01 01 33\r7E9 03 7F 03 12\r>")).toEqual(["P0133"]);
  });

  test("labels the codes with the requested service", () => {
    const r = parseDTCReply("47 01 01 33 00 00 00\r>", "pending", { protocol: "can" });
    expect(r.ok && r.codes[0]!.status).toBe("pending");
  });
});
