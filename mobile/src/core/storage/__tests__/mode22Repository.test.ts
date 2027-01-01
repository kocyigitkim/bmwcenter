jest.mock("../db", () => ({ db: {}, realDb: {} }));

import { Mode22Buffer, thin, type Mode22Sample } from "../mode22Repository";

const s = (ts: number, did = 0x4402) => ({ ts, did, value: ts, raw: "00B8" });

describe("Mode22Buffer", () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  test("drops samples when no trip is recording", async () => {
    const write = jest.fn(async () => undefined);
    const b = new Mode22Buffer(write, 5000);
    b.add(s(1));
    expect(b.size).toBe(0);
    await b.flush();
    expect(write).not.toHaveBeenCalled();
  });

  test("keeps every read, even unchanged values, and writes them in one batch after the interval", async () => {
    const batches: Mode22Sample[][] = [];
    const b = new Mode22Buffer(async (r) => void batches.push(r), 5000);
    b.activeTripId = () => "trip1";
    b.add(s(1));
    b.add(s(2)); // same value, still a sample
    b.add(s(3, 0x4300));
    jest.advanceTimersByTime(4999);
    expect(batches).toHaveLength(0);
    jest.advanceTimersByTime(2);
    await b.flush();
    expect(batches).toHaveLength(1);
    expect(batches[0]).toHaveLength(3);
    expect(batches[0]![0]).toMatchObject({ tripId: "trip1", ts: 1, did: 0x4402, raw: "00B8" });
    expect(b.size).toBe(0);
  });

  test("flush on demand (trip end, background) writes right away", async () => {
    const write = jest.fn(async () => undefined);
    const b = new Mode22Buffer(write, 5000);
    b.activeTripId = () => "t";
    b.add(s(1));
    await b.flush();
    expect(write).toHaveBeenCalledTimes(1);
  });

  test("a failed write keeps the rows for the next flush", async () => {
    let fail = true;
    const write = jest.fn(async () => {
      if (fail) throw new Error("disk");
    });
    const b = new Mode22Buffer(write, 5000);
    b.activeTripId = () => "t";
    b.add(s(1));
    await b.flush();
    expect(b.size).toBe(1);
    fail = false;
    await b.flush();
    expect(b.size).toBe(0);
  });

  test("a discarded trip's pending rows are never written", async () => {
    const write = jest.fn(async () => undefined);
    const b = new Mode22Buffer(write, 5000);
    b.activeTripId = () => "gone";
    b.add(s(1));
    b.drop("gone");
    await b.flush();
    expect(write).not.toHaveBeenCalled();
  });
});

test("thin keeps the order and the last point", () => {
  const rows = Array.from({ length: 1000 }, (_, i) => i);
  const t = thin(rows, 100);
  expect(t.length).toBeLessThanOrEqual(101);
  expect(t[t.length - 1]).toBe(999);
  expect(thin([1, 2, 3], 100)).toEqual([1, 2, 3]);
});

describe("simulated data never reaches the real store", () => {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const { setScope } = require("../../session/scope") as typeof import("../../session/scope");

  test("buffered samples of a simulated trip are dropped when the scope switches to real mid-trip", async () => {
    const write = jest.fn(async () => undefined);
    const b = new Mode22Buffer(write, 5000);
    b.activeTripId = () => "sim-trip";
    setScope({ simulated: true });
    b.add(s(1));
    b.add(s(2));
    setScope({ simulated: false }); // the switch happens before the buffer was flushed
    await b.flush();
    expect(write).not.toHaveBeenCalled();
    // real samples after the switch are written normally
    b.add(s(3));
    await b.flush();
    expect(write).toHaveBeenCalledTimes(1);
    expect((write.mock.calls as unknown as unknown[][])[0]![0]).toHaveLength(1);
    setScope({ simulated: true });
  });
});
