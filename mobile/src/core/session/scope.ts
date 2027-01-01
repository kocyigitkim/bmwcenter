/** Which vehicle and which store every read and write belongs to. No imports,
 * so every storage module can depend on it without an import cycle. */
export interface DataScope {
  vehicleId?: string;
  simulated: boolean;
}

type Listener = (next: DataScope, prev: DataScope) => void;

// Simulated by default so nothing reaches real storage before startup has set
// the real value.
let scope: DataScope = { vehicleId: undefined, simulated: true };
const listeners = new Set<Listener>();
const hooks: Array<() => Promise<void>> = [];

export function currentScope(): DataScope {
  return scope;
}

export function isSimulated(): boolean {
  return scope.simulated;
}

export function setScope(patch: Partial<DataScope>): void {
  const next = { ...scope, ...patch };
  if (next.vehicleId === scope.vehicleId && next.simulated === scope.simulated) return;
  const prev = scope;
  scope = next;
  for (const fn of [...listeners]) fn(next, prev);
}

export function onScopeChange(fn: Listener): () => void {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

export function registerBeforeScopeChange(fn: () => Promise<void>): () => void {
  hooks.push(fn);
  return () => {
    const i = hooks.indexOf(fn);
    if (i >= 0) hooks.splice(i, 1);
  };
}

/** Lets in-flight work (an active trip, pending odometer km) land in the store
 * it belongs to before the scope flips. Hook errors are ignored. */
export async function prepareScopeChange(): Promise<void> {
  for (const fn of [...hooks]) {
    try {
      await fn();
    } catch {
      // A failing hook must not block the switch.
    }
  }
}
