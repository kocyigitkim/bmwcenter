import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  orderBy,
  query,
  setDoc,
  writeBatch,
} from "@react-native-firebase/firestore";
import { collectBackup, applyBackup } from "../backup/backupService";
import { parseBackup, serializeBackup } from "../backup/backupFormat";

const CHUNK_SIZE = 180_000;
// Each serialized chunk can be ~720 KB, so keep each batch well below
// Firestore's 10 MiB request limit as well as its 500-write limit.
const BATCH_SIZE = 10;
const cloudDb = getFirestore();

function splitText(text: string): string[] {
  const chunks: string[] = [];
  let start = 0;
  while (start < text.length) {
    let end = Math.min(start + CHUNK_SIZE, text.length);
    // Do not split a UTF-16 surrogate pair at a chunk boundary.
    if (end < text.length) {
      const last = text.charCodeAt(end - 1);
      if (last >= 0xd800 && last <= 0xdbff) end -= 1;
    }
    chunks.push(text.slice(start, end));
    start = end;
  }
  return chunks.length ? chunks : [""];
}

interface CloudBackupManifest {
  snapshotId: string;
  chunkCount: number;
  contentHash?: string;
}

async function readBackupManifest(uid: string): Promise<CloudBackupManifest | undefined> {
  const manifest = await getDoc(doc(cloudDb, "users", uid, "cloudSync", "current"));
  const info = manifest.data();
  if (!manifest.exists() || !info) return undefined;

  const snapshotId = typeof info.snapshotId === "string" ? info.snapshotId : "";
  const chunkCount = typeof info.chunkCount === "number" ? info.chunkCount : 0;
  if (!snapshotId || chunkCount < 1 || chunkCount > 20_000) {
    throw new Error("Cloud backup manifest is invalid.");
  }

  return {
    snapshotId,
    chunkCount,
    contentHash: typeof info.contentHash === "string" ? info.contentHash : undefined,
  };
}

async function downloadBackup(uid: string, manifest: CloudBackupManifest) {
  const chunks = query(
    collection(cloudDb, "users", uid, "cloudBackups", manifest.snapshotId, "chunks"),
    orderBy("index")
  );
  const snapshot = await getDocs(chunks);
  if (snapshot.size !== manifest.chunkCount) throw new Error("Cloud backup is incomplete.");
  const text = snapshot.docs.map((chunk) => chunk.data().text).join("");
  const parsed = parseBackup(text);
  if (!parsed.ok) throw new Error(`Cloud backup is invalid: ${parsed.problem}`);
  return parsed.payload;
}

function contentHash(payload: ReturnType<typeof collectBackup>): string {
  // Platform, app version, and backup timestamp differ between devices; omit
  // them so unchanged records do not trigger another full cloud upload.
  const stable = (value: unknown): string => {
    if (Array.isArray(value)) return `[${value.map(stable).join(",")}]`;
    if (typeof value === "object" && value != null) {
      const object = value as Record<string, unknown>;
      return `{${Object.keys(object).sort().map((key) => `${JSON.stringify(key)}:${stable(object[key])}`).join(",")}}`;
    }
    return JSON.stringify(value) ?? "null";
  };
  const tables = Object.fromEntries(
    Object.entries(payload.tables)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([table, rows]) => [table, rows.map((row) => stable(row)).sort().map((row) => JSON.parse(row))])
  );
  const canonical = stable({ ...payload, createdAt: 0, app: {}, tables });
  let a = 0x811c9dc5;
  let b = 0x9e3779b9;
  for (let i = 0; i < canonical.length; i++) {
    const code = canonical.charCodeAt(i);
    a = Math.imul(a ^ code, 0x01000193);
    b = Math.imul(b ^ code, 0x85ebca6b);
  }
  return `${(a >>> 0).toString(16)}${(b >>> 0).toString(16)}`;
}

async function writeBackup(uid: string, text: string, hash: string): Promise<void> {
  const snapshotId = `${Date.now()}_${Math.random().toString(36).slice(2, 10)}`;
  const chunks = splitText(text);
  const snapshotRef = doc(cloudDb, "users", uid, "cloudBackups", snapshotId);
  await setDoc(snapshotRef, { createdAt: Date.now(), chunkCount: chunks.length });

  for (let offset = 0; offset < chunks.length; offset += BATCH_SIZE) {
    const batch = writeBatch(cloudDb);
    chunks.slice(offset, offset + BATCH_SIZE).forEach((chunk, localIndex) => {
      const index = offset + localIndex;
      batch.set(doc(cloudDb, "users", uid, "cloudBackups", snapshotId, "chunks", String(index).padStart(6, "0")), {
        index,
        text: chunk,
      });
    });
    await batch.commit();
  }

  // Publish the pointer only after every chunk has been written successfully.
  await setDoc(doc(cloudDb, "users", uid, "cloudSync", "current"), {
    snapshotId,
    chunkCount: chunks.length,
    contentHash: hash,
    updatedAt: Date.now(),
  });

  // Keep only the current complete snapshot to avoid unbounded backup growth.
  try {
    const oldSnapshots = await getDocs(collection(cloudDb, "users", uid, "cloudBackups"));
    for (const old of oldSnapshots.docs) {
      if (old.id === snapshotId) continue;
      const oldChunks = await getDocs(collection(cloudDb, "users", uid, "cloudBackups", old.id, "chunks"));
      for (let offset = 0; offset < oldChunks.size; offset += BATCH_SIZE) {
        const batch = writeBatch(cloudDb);
        oldChunks.docs.slice(offset, offset + BATCH_SIZE).forEach((chunk) => batch.delete(chunk.ref));
        await batch.commit();
      }
      await deleteDoc(old.ref);
    }
  } catch {
    // The published snapshot is already complete; cleanup can be retried later.
  }
}

async function performSync(uid: string): Promise<{ records: number; restored: number }> {
  let payload = collectBackup();
  const manifest = await readBackupManifest(uid);
  let restored = 0;

  if (manifest && manifest.contentHash !== contentHash(payload)) {
    const remote = await downloadBackup(uid, manifest);
    const outcome = applyBackup(remote, "merge");
    if (!outcome.ok) throw new Error("Could not merge cloud backup into local data.");
    restored = outcome.inserted ?? 0;
    payload = collectBackup();
  }

  const hash = contentHash(payload);
  const records = Object.values(payload.tables).reduce((count, rows) => count + rows.length, 0);
  if (!manifest || manifest.contentHash !== hash) {
    await writeBackup(uid, serializeBackup(payload), hash);
  }
  return { records, restored };
}

// Serialize auto-sync, foreground events and the manual button so two snapshots
// cannot race to replace the same account's manifest.
let syncQueue: Promise<unknown> = Promise.resolve();

export function syncCloudBackup(uid: string): Promise<{ records: number; restored: number }> {
  const next = syncQueue.then(() => performSync(uid));
  syncQueue = next.catch(() => undefined);
  return next;
}
