import { useEffect, useState } from "react";

/** A shown value older than this (time since its last successful adapter read) counts as stale. */
export const STALE_AFTER_MS = 10_000;

/** Time of the last successful read per snapshot field. Plain object: writing it never renders anything. */
const lastRead: Record<string, number> = {};

export function markRead(fields: Iterable<string>, now = Date.now()): void {
  for (const f of fields) if (f !== "timestamp") lastRead[f] = now;
}

export function resetFreshness(): void {
  for (const k of Object.keys(lastRead)) delete lastRead[k];
}

/** A field never read in this session is not stale: there is nothing shown to be out of date. */
export function fieldsStale(fields: readonly string[] | undefined, now = Date.now()): boolean {
  return !!fields?.some((f) => lastRead[f] != null && now - lastRead[f]! > STALE_AFTER_MS);
}

const listeners = new Set<() => void>();
let timer: ReturnType<typeof setInterval> | undefined;

function subscribe(fn: () => void): () => void {
  listeners.add(fn);
  timer ??= setInterval(() => listeners.forEach((l) => l()), 1000);
  return () => {
    listeners.delete(fn);
    if (listeners.size === 0 && timer) {
      clearInterval(timer);
      timer = undefined;
    }
  };
}

/** Re-checks once a second on one shared ticker and re-renders only when the answer flips. */
export function useIsStale(fields: readonly string[] | undefined): boolean {
  const key = fields?.join(",") ?? "";
  const [stale, setStale] = useState(() => fieldsStale(fields));
  useEffect(() => {
    if (!key) return setStale(false);
    const check = () => setStale(fieldsStale(key.split(",")));
    check();
    return subscribe(check);
  }, [key]);
  return stale;
}
