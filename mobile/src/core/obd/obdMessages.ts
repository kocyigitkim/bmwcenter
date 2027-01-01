/**
 * Turns the raw text an ELM327 prints into per-ECU messages: drops echo, prompt
 * and status text, strips CAN/non-CAN headers, and reassembles multi-frame
 * replies (both the ELM `00A` + `0:`/`1:` form and raw ISO-TP frames).
 */

export interface ObdMessage {
  /** CAN id or ECU address when headers are on; empty otherwise. */
  ecu: string;
  /** Service byte first (e.g. 43), no PCI/header/checksum. */
  bytes: number[];
  /** `can` or `nonCan` when the line shape proves it, else `unknown`. */
  kind: "can" | "nonCan" | "unknown";
  /** False when a multi-frame reply is shorter than its declared length. */
  complete: boolean;
}

export interface ExtractedReply {
  messages: ObdMessage[];
  noData: boolean;
  /** First adapter error text seen (`?` included), if any. */
  errorText?: string;
}

const HEX = /^[0-9A-F]+$/;
const ERROR_TEXT = /UNABLE TO CONNECT|ERROR|STOPPED|BUFFER FULL|BUS BUSY|LV RESET/;
const NON_CAN_FIRST = ["48", "68", "41", "61"];

function pairs(s: string): number[] {
  const out: number[] = [];
  for (let i = 0; i + 1 < s.length; i += 2) out.push(parseInt(s.slice(i, i + 2), 16));
  return out;
}

interface LineBytes {
  ecu: string;
  bytes: number[];
  /** `can` for a CAN header line (bytes still carry the PCI), `nonCan` for a stripped non-CAN header. */
  header?: "can" | "nonCan";
}

function splitLine(line: string): LineBytes | undefined {
  const tokens = line.split(/\s+/).filter(Boolean);
  if (tokens.length === 0 || !tokens.every((t) => HEX.test(t))) return undefined;
  if (tokens.length === 1) {
    const t = tokens[0]!;
    if (t.length >= 5 && t.length % 2 === 1 && t.startsWith("7")) {
      return { ecu: t.slice(0, 3), bytes: pairs(t.slice(3)), header: "can" };
    }
    if (t.length >= 12 && t.length % 2 === 0 && t.startsWith("18DA")) {
      return { ecu: t.slice(0, 8), bytes: pairs(t.slice(8)), header: "can" };
    }
    return t.length % 2 === 0 ? { ecu: "", bytes: pairs(t) } : undefined;
  }
  const rest = tokens.slice(1);
  if ((tokens[0]!.length === 3 || tokens[0]!.length === 8) && rest.every((t) => t.length === 2)) {
    return { ecu: tokens[0]!, bytes: rest.map((t) => parseInt(t, 16)), header: "can" };
  }
  if (!tokens.every((t) => t.length === 2)) return undefined;
  const nonCanHeader =
    (tokens[1] === "6B" && NON_CAN_FIRST.includes(tokens[0]!)) ||
    (tokens[1] === "F1" && (parseInt(tokens[0]!, 16) & 0x80) !== 0 && tokens.length > 4);
  const all = tokens.map((t) => parseInt(t, 16));
  if (nonCanHeader) return { ecu: tokens[2]!, bytes: all.slice(3, -1), header: "nonCan" };
  return { ecu: "", bytes: all };
}

/**
 * @param extended true when replies carry a BMW extended-address byte before the
 *   ISO-TP PCI on header lines (`612 F1 05 62 ...`).
 */
export function extractMessages(raw: string, opts: { sentCommand?: string; extended?: boolean } = {}): ExtractedReply {
  const echo = opts.sentCommand?.toUpperCase().replace(/\s+/g, "");
  const lines = raw
    .toUpperCase()
    .split(/[\r\n]+/)
    .map((l) => l.replace(/>/g, "").trim())
    .filter((l) => l.length > 0);

  const messages: ObdMessage[] = [];
  let noData = false;
  let errorText: string | undefined;
  let group: { declared: number; bytes: number[] } | undefined;
  const isotp = new Map<string, { total: number; bytes: number[] }>();

  const flushGroup = () => {
    if (!group) return;
    messages.push({
      ecu: "",
      bytes: group.bytes.slice(0, group.declared),
      kind: "can",
      complete: group.bytes.length >= group.declared,
    });
    group = undefined;
  };

  lines.forEach((line, i) => {
    if (line.includes("NO DATA")) {
      noData = true;
      return;
    }
    const indexed = /^([0-9A-F]):\s*(.*)$/.exec(line);
    if (indexed) {
      if (group) group.bytes.push(...pairs(indexed[2]!.replace(/\s+/g, "")));
      return;
    }
    flushGroup();
    if (echo && line.replace(/\s+/g, "") === echo) return;
    if (/^[0-9A-F]{3}$/.test(line) && /^0:/.test(lines[i + 1] ?? "")) {
      group = { declared: parseInt(line, 16), bytes: [] };
      return;
    }
    const split = splitLine(line);
    if (!split) {
      if (!errorText && (ERROR_TEXT.test(line) || line === "?")) errorText = line;
      return;
    }
    if (split.header === "nonCan") {
      messages.push({ ecu: split.ecu, bytes: split.bytes, kind: "nonCan", complete: true });
      return;
    }
    if (split.header === "can") {
      const b = opts.extended ? split.bytes.slice(1) : split.bytes;
      const pci = b[0];
      if (pci == null) return;
      const type = pci >> 4;
      if (type === 0) {
        const len = pci & 0x0f;
        messages.push({ ecu: split.ecu, bytes: b.slice(1, 1 + len), kind: "can", complete: b.length - 1 >= len });
      } else if (type === 1 && b.length >= 2) {
        isotp.set(split.ecu, { total: ((pci & 0x0f) << 8) | b[1]!, bytes: b.slice(2) });
      } else if (type === 2) {
        isotp.get(split.ecu)?.bytes.push(...b.slice(1));
      }
      return;
    }
    messages.push({ ecu: "", bytes: split.bytes, kind: "unknown", complete: true });
  });
  flushGroup();
  for (const [ecu, m] of isotp) {
    messages.push({ ecu, bytes: m.bytes.slice(0, m.total), kind: "can", complete: m.bytes.length >= m.total });
  }
  return { messages, noData, errorText };
}
