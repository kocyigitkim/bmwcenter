import { storage } from "../settings/appSettings";
import { currentScope, isSimulated, onScopeChange } from "../session/scope";

/** `base` for no vehicle, `base.v.<id>` for a vehicle's own value. */
export function scopedKey(base: string, vehicleId?: string): string {
  return vehicleId ? `${base}.v.${vehicleId}` : base;
}

// While simulated, writes live here (null = removed this session) and never
// reach the real storage. Reads fall through to the real value.
const memory = new Map<string, string | null>();
onScopeChange(() => memory.clear());

const key = (base: string) => scopedKey(base, currentScope().vehicleId);

export const scopedStorage = {
  getString(base: string): string | undefined {
    const k = key(base);
    if (isSimulated() && memory.has(k)) return memory.get(k) ?? undefined;
    return storage.getString(k);
  },
  set(base: string, value: string): void {
    if (isSimulated()) memory.set(key(base), value);
    else storage.set(key(base), value);
  },
  remove(base: string): void {
    if (isSimulated()) memory.set(key(base), null);
    else storage.remove(key(base));
  },
};
