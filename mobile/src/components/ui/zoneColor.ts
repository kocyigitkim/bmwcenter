import { semanticColorKey, type SemanticColor } from "@/design/tokens";
import type { colorsFor } from "@/design/tokens";

/** Colour for a zone state; undefined when nominal or unknown so callers fall back to the accent.
 * Attention uses the yellow-leaning `semWarn` so it reads apart from the orange accent. */
export function zoneColor(colors: ReturnType<typeof colorsFor>, semantic: SemanticColor): string | undefined {
  if (semantic === "attention") return colors.semWarn;
  if (semantic === "critical" || semantic === "cold") return colors[semanticColorKey[semantic]];
  return undefined;
}
