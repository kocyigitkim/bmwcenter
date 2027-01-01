import { AppState } from "react-native";
import { and, asc, eq, sql } from "drizzle-orm";
import { db } from "./db";
import { tripMode22Samples } from "./schema";
import { isSimulated, onScopeChange } from "../session/scope";

export interface Mode22Sample {
  tripId: string;
  ts: number;
  did: number;
  value: number;
  raw: string;
}

export interface Mode22Summary {
  did: number;
  count: number;
  min: number;
  avg: number;
  max: number;
}

/** SQLite caps bound variables per statement; 5 columns x 100 rows stays far below it. */
const CHUNK = 100;
export const FLUSH_MS = 5000;
/** Never let a disk that keeps failing grow memory without bound. */
const MAX_BUFFER = 20_000;

/** Every n-th row, always keeping the last one. */
export function thin<T>(rows: T[], maxPoints: number): T[] {
  if (rows.length <= maxPoints) return rows;
  const step = Math.ceil(rows.length / maxPoints);
  const out = rows.filter((_, i) => i % step === 0);
  if (out[out.length - 1] !== rows[rows.length - 1]) out.push(rows[rows.length - 1]!);
  return out;
}

export const mode22Samples = {
  /** One transaction for the whole batch, in statements small enough for SQLite's variable limit. */
  async insertBatch(rows: Mode22Sample[]): Promise<void> {
    db.transaction((tx) => {
      for (let i = 0; i < rows.length; i += CHUNK) {
        tx.insert(tripMode22Samples).values(rows.slice(i, i + CHUNK)).run();
      }
    });
  },

  /** One aggregate query for the whole trip. */
  async summaryByTrip(tripId: string): Promise<Mode22Summary[]> {
    return db
      .select({
        did: tripMode22Samples.did,
        count: sql<number>`count(*)`,
        min: sql<number>`min(${tripMode22Samples.value})`,
        avg: sql<number>`avg(${tripMode22Samples.value})`,
        max: sql<number>`max(${tripMode22Samples.value})`,
      })
      .from(tripMode22Samples)
      .where(eq(tripMode22Samples.tripId, tripId))
      .groupBy(tripMode22Samples.did);
  },

  /** A single DID's trace in time order, thinned to about `maxPoints`. */
  async seriesByTrip(tripId: string, did: number, maxPoints = 400): Promise<Array<{ ts: number; value: number }>> {
    const rows = await db
      .select({ ts: tripMode22Samples.ts, value: tripMode22Samples.value })
      .from(tripMode22Samples)
      .where(and(eq(tripMode22Samples.tripId, tripId), eq(tripMode22Samples.did, did)))
      .orderBy(asc(tripMode22Samples.ts));
    return thin(rows, maxPoints);
  },

  /** Everything, for the CSV export. */
  async allByTrip(tripId: string): Promise<Array<{ ts: number; did: number; value: number; raw: string }>> {
    return db
      .select({ ts: tripMode22Samples.ts, did: tripMode22Samples.did, value: tripMode22Samples.value, raw: tripMode22Samples.raw })
      .from(tripMode22Samples)
      .where(eq(tripMode22Samples.tripId, tripId))
      .orderBy(asc(tripMode22Samples.ts));
  },

  async deleteByTrip(tripId: string): Promise<void> {
    mode22Buffer.drop(tripId);
    await db.delete(tripMode22Samples).where(eq(tripMode22Samples.tripId, tripId));
  },

  async deleteAll(): Promise<void> {
    mode22Buffer.drop();
    await db.delete(tripMode22Samples);
  },
};

/**
 * Collects samples in memory and writes them in one go, so the poll loop never waits on the disk.
 * Samples are only taken while the trip recorder says a trip is recording; with no trip they are dropped.
 */
export class Mode22Buffer {
  /** Each row remembers whether it was taken in the simulator; such rows never reach a real store. */
  private rows: Array<Mode22Sample & { sim: boolean }> = [];
  private timer: ReturnType<typeof setTimeout> | undefined;
  private flushing: Promise<void> = Promise.resolve();

  constructor(
    private write: (rows: Mode22Sample[]) => Promise<void> = (r) => mode22Samples.insertBatch(r),
    private flushMs = FLUSH_MS
  ) {}

  /** Returns the recording trip's id, or undefined when no trip is recording. Set by the trip recorder. */
  activeTripId: () => string | undefined = () => undefined;

  get size(): number {
    return this.rows.length;
  }

  add(sample: Omit<Mode22Sample, "tripId">): void {
    const tripId = this.activeTripId();
    if (!tripId) return;
    if (this.rows.length >= MAX_BUFFER) this.rows.splice(0, this.rows.length - MAX_BUFFER + 1);
    this.rows.push({ tripId, ...sample, sim: isSimulated() });
    this.timer ??= setTimeout(() => void this.flush(), this.flushMs);
  }

  /** Rows of one trip (or all) that must never be written, e.g. a discarded trip. */
  drop(tripId?: string): void {
    this.rows = tripId ? this.rows.filter((r) => r.tripId !== tripId) : [];
  }

  /** One transaction-sized write of everything buffered. A failed write puts the rows back. */
  flush(): Promise<void> {
    if (this.timer) clearTimeout(this.timer);
    this.timer = undefined;
    this.flushing = this.flushing.then(async () => {
      // Rows from another scope than the current one are dropped, never written to the wrong store.
      const batch = this.rows.filter((r) => r.sim === isSimulated());
      this.rows = [];
      if (batch.length === 0) return;
      try {
        await this.write(batch.map(({ sim: _sim, ...row }) => row));
      } catch {
        this.rows = [...batch, ...this.rows].slice(-MAX_BUFFER);
      }
    });
    return this.flushing;
  }
}

export const mode22Buffer = new Mode22Buffer();

// Anything still buffered belongs to the scope being left (the recorder flushes it first).
onScopeChange(() => mode22Buffer.drop());

// The app going to the background must not lose the last few seconds.
AppState.addEventListener("change", (state) => {
  if (state !== "active") void mode22Buffer.flush();
});
