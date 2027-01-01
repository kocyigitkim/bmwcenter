import React, { Children } from "react";
import { ActivityIndicator, KeyboardAvoidingView, Modal, Platform, Pressable, StyleSheet, Switch, Text, TextInput, View, type StyleProp, type TextInputProps, type ViewStyle } from "react-native";
import Animated, { useReducedMotion } from "react-native-reanimated";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useTheme } from "@/design/theme";
import { DSFont, DSGlow, DSRadius, DSSpace, ITALIC_NUM, withAlpha } from "@/design/tokens";
import { GlassCard } from "./GlassCard";
import { PressableScale } from "./PressableScale";
import { entering } from "./motion";

type MCIName = keyof typeof MaterialCommunityIcons.glyphMap;

export function SectionHeader({ title, right }: { title: string; right?: React.ReactNode }) {
  const { colors } = useTheme();
  return (
    <View style={styles.sectionHeader}>
      <Text style={[styles.sectionTitle, { color: colors.contentSecondary }]} accessibilityRole="header">{title}</Text>
      {right}
    </View>
  );
}

/** A titled glass card that stacks rows with hairline dividers. */
/** Stacks children with hairline dividers between them (none above a Hint). */
export function Divided({ children }: { children?: React.ReactNode }) {
  const { colors } = useTheme();
  return (
    <>
      {Children.toArray(children).map((r, i) => (
        <View key={i} style={i > 0 && (r as React.ReactElement).type !== Hint && { borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(colors.hairline, 0.7) }}>{r}</View>
      ))}
    </>
  );
}

export function Section({ title, children, hint, glow, index }: { title?: string; children?: React.ReactNode; hint?: string; glow?: boolean; index?: number }) {
  const { colors } = useTheme();
  const reduce = useReducedMotion();
  const body = (
    <View>
      {!!title && <SectionHeader title={title} />}
      <GlassCard padding={DSSpace.s1} glow={glow}>
        <Divided>{children}</Divided>
      </GlassCard>
      {!!hint && <Text style={[styles.hint, { color: colors.contentTertiary }]}>{hint}</Text>}
    </View>
  );
  return index == null ? body : <Animated.View entering={entering(index, reduce)}>{body}</Animated.View>;
}

/** Small explanatory text inside a Section; sits under the row above without a divider. */
export function Hint({ children }: { children: React.ReactNode }) {
  const { colors } = useTheme();
  return <Text style={[styles.hint, { color: colors.contentTertiary, paddingTop: 0, paddingHorizontal: DSSpace.s3, paddingBottom: DSSpace.s2 }]}>{children}</Text>;
}

/** Row for lists and settings: icon, title (+ subtitle), optional value / trailing node, chevron when pressable. */
export function ListRow({ icon, title, subtitle, value, onPress, trailing, tone = "default", chevron, accessibilityLabel }: {
  icon?: MCIName; title: string; subtitle?: string; value?: string; onPress?: () => void; trailing?: React.ReactNode;
  tone?: "default" | "danger"; chevron?: boolean; accessibilityLabel?: string;
}) {
  const { colors } = useTheme();
  const tint = tone === "danger" ? colors.semCritical : colors.accent;
  const content = (
    <View style={styles.row}>
      {icon && <MaterialCommunityIcons name={icon} size={20} color={tint} />}
      <View style={styles.rowText}>
        <Text style={[styles.rowTitle, { color: tone === "danger" ? colors.semCritical : colors.contentPrimary }]}>{title}</Text>
        {!!subtitle && <Text style={[styles.rowSub, { color: colors.contentTertiary }]}>{subtitle}</Text>}
      </View>
      {!!value && <Text style={[styles.rowValue, ITALIC_NUM, { color: colors.contentSecondary }]}>{value}</Text>}
      {trailing}
      {(chevron ?? !!onPress) && !!onPress && <MaterialCommunityIcons name="chevron-right" size={18} color={colors.contentTertiary} />}
    </View>
  );
  if (!onPress) return content;
  return (
    <PressableScale accessibilityRole="button" accessibilityLabel={accessibilityLabel ?? title} onPress={onPress} scaleTo={0.985}>
      {content}
    </PressableScale>
  );
}

/** Flat-to-glass style for screens that still lay out their own cards: same fill, hairline edge and radius as GlassCard. */
export function glassSurface(colors: { glassBottom: string; glassEdge: string }): ViewStyle {
  return { backgroundColor: colors.glassBottom, borderColor: colors.glassEdge, borderWidth: 1, borderRadius: DSRadius.glass };
}

/** Switch themed with the accent. */
export function AccentSwitch({ value, onValueChange, disabled }: { value: boolean; onValueChange: (v: boolean) => void; disabled?: boolean }) {
  const { colors } = useTheme();
  return (
    <Switch
      value={value}
      onValueChange={onValueChange}
      disabled={disabled}
      trackColor={{ false: colors.surface3, true: colors.accent }}
      thumbColor={colors.onAccent}
      ios_backgroundColor={colors.surface3}
    />
  );
}

/** Glass card with an icon + title header and an optional status chip, for form-like panels. */
export function Panel({ icon, title, chip, tint, children, glow, onPress }: {
  icon?: MCIName; title: string; chip?: { label: string; color: string }; tint?: string; children?: React.ReactNode; glow?: boolean; onPress?: () => void;
}) {
  const { colors } = useTheme();
  const c = tint ?? colors.accent;
  return (
    <GlassCard glow={glow} onPress={onPress}>
      <View style={styles.panelHead}>
        {icon && (
          <View style={[styles.panelIcon, { backgroundColor: withAlpha(c, 0.14) }]}>
            <MaterialCommunityIcons name={icon} size={18} color={c} />
          </View>
        )}
        <Text style={[styles.panelTitle, { color: colors.contentPrimary }]} numberOfLines={2}>{title}</Text>
        {chip && (
          <View style={[styles.panelChip, { backgroundColor: withAlpha(chip.color, 0.14) }]}>
            <Text style={{ color: chip.color, fontSize: 11, fontWeight: "700" }}>{chip.label}</Text>
          </View>
        )}
      </View>
      {children}
    </GlassCard>
  );
}

export function SwitchRow({ label, hint, value, onValueChange }: { label: string; hint?: string; value: boolean; onValueChange: (v: boolean) => void }) {
  const { colors } = useTheme();
  return (
    <View style={styles.row}>
      <View style={styles.rowText}>
        <Text style={[styles.rowTitle, { color: colors.contentPrimary }]}>{label}</Text>
        {!!hint && <Text style={[styles.rowSub, { color: colors.contentTertiary }]}>{hint}</Text>}
      </View>
      <AccentSwitch value={value} onValueChange={onValueChange} />
    </View>
  );
}

export function Chip({ label, selected, onPress, icon, accessibilityLabel }: { label: string; selected?: boolean; onPress?: () => void; icon?: MCIName; accessibilityLabel?: string }) {
  const { colors, scheme } = useTheme();
  const tint = selected ? colors.accent : colors.contentSecondary;
  return (
    <PressableScale
      accessibilityRole="button"
      accessibilityState={{ selected: !!selected }}
      accessibilityLabel={accessibilityLabel ?? label}
      onPress={onPress}
      style={[
        styles.chip,
        {
          backgroundColor: selected ? withAlpha(colors.accent, 0.16) : colors.glassBottom,
          borderColor: selected ? colors.accent : colors.glassEdge,
          shadowColor: colors.accent,
          shadowOpacity: selected ? 0.45 * DSGlow.strength[scheme] : 0,
        },
      ]}
    >
      {icon && <MaterialCommunityIcons name={icon} size={14} color={tint} />}
      <Text style={[styles.chipText, { color: selected ? colors.contentPrimary : colors.contentSecondary }]} numberOfLines={1}>{label}</Text>
    </PressableScale>
  );
}

/** Single-choice chips with an optional label above (settings segments, filters, ranges). */
export function ChipGroup<T extends string | number>({ label, value, options, onChange, wrap = true }: {
  label?: string; value: T; options: Array<{ value: T; label: string }>; onChange: (v: T) => void; wrap?: boolean;
}) {
  const { colors } = useTheme();
  return (
    <View style={styles.groupRow}>
      {!!label && <Text style={[styles.rowTitle, { color: colors.contentPrimary, marginBottom: DSSpace.s2 }]}>{label}</Text>}
      <View style={[styles.chips, wrap && { flexWrap: "wrap" }]}>
        {options.map((o) => <Chip key={String(o.value)} label={o.label} selected={o.value === value} onPress={() => onChange(o.value)} />)}
      </View>
    </View>
  );
}

type ButtonVariant = "primary" | "secondary" | "danger";

export function Button({ label, onPress, variant = "primary", icon, disabled, loading, size = "md", inline, accessibilityLabel, style }: {
  label: string; onPress: () => void; variant?: ButtonVariant; icon?: MCIName; disabled?: boolean; loading?: boolean;
  size?: "sm" | "md"; inline?: boolean; accessibilityLabel?: string; style?: StyleProp<ViewStyle>;
}) {
  const { colors, scheme } = useTheme();
  const glow = DSGlow.strength[scheme];
  const fg = variant === "primary" ? colors.onAccent : variant === "danger" ? colors.semCritical : colors.contentPrimary;
  const bg = variant === "primary" ? colors.accent : variant === "danger" ? withAlpha(colors.semCritical, 0.12) : colors.glassBottom;
  const border = variant === "primary" ? colors.accentHi : variant === "danger" ? withAlpha(colors.semCritical, 0.7) : colors.glassEdge;
  return (
    <PressableScale
      accessibilityRole="button"
      accessibilityLabel={accessibilityLabel ?? label}
      accessibilityState={{ disabled: !!(disabled || loading), busy: !!loading }}
      onPress={onPress}
      disabled={disabled || loading}
      style={[
        styles.btn,
        { height: size === "sm" ? 36 : 48, backgroundColor: bg, borderColor: border, opacity: disabled ? 0.45 : 1 },
        variant === "primary" && { shadowColor: colors.accent, shadowOpacity: 0.5 * glow, shadowRadius: 12, shadowOffset: { width: 0, height: 0 } },
        inline && { alignSelf: "flex-start" },
        style,
      ]}
    >
      {loading ? <ActivityIndicator size="small" color={fg} /> : icon ? <MaterialCommunityIcons name={icon} size={18} color={fg} /> : null}
      <Text style={[styles.btnText, { color: fg, fontSize: size === "sm" ? DSFont.label : 15 }]} numberOfLines={1}>{label}</Text>
    </PressableScale>
  );
}
type BtnProps = Omit<React.ComponentProps<typeof Button>, "variant">;
export const PrimaryButton = (p: BtnProps) => <Button {...p} variant="primary" />;
export const SecondaryButton = (p: BtnProps) => <Button {...p} variant="secondary" />;
export const DangerButton = (p: BtnProps) => <Button {...p} variant="danger" />;

export function EmptyState({ icon = "tray-remove", title, hint, action }: { icon?: MCIName; title: string; hint?: string; action?: React.ReactNode }) {
  const { colors } = useTheme();
  return (
    <View style={styles.empty}>
      <View style={[styles.emptyIcon, { backgroundColor: colors.dialFace, borderColor: colors.glassEdge }]}>
        <MaterialCommunityIcons name={icon} size={26} color={colors.accent} />
      </View>
      <Text style={[styles.rowTitle, { color: colors.contentPrimary, textAlign: "center" }]}>{title}</Text>
      {!!hint && <Text style={[styles.rowSub, { color: colors.contentTertiary, textAlign: "center" }]}>{hint}</Text>}
      {action}
    </View>
  );
}

/** Label + bold italic value (+ unit) on a glass card. */
export function StatTile({ label, value, unit, icon, color, style, onPress }: {
  label: string; value: string; unit?: string; icon?: MCIName; color?: string; style?: StyleProp<ViewStyle>; onPress?: () => void;
}) {
  const { colors } = useTheme();
  return (
    <GlassCard padding={14} style={[{ flex: 1 }, style]} onPress={onPress}>
      <View style={styles.statTop}>
        {icon && <MaterialCommunityIcons name={icon} size={16} color={color ?? colors.contentSecondary} />}
        <Text style={{ color: colors.contentSecondary, fontSize: DSFont.label, flexShrink: 1 }} numberOfLines={1}>{label}</Text>
      </View>
      <View style={styles.statValue}>
        <Text style={[ITALIC_NUM, { color: color ?? colors.contentPrimary, fontSize: DSFont.cardValue }]} numberOfLines={1} adjustsFontSizeToFit>{value}</Text>
        {!!unit && <Text style={{ color: colors.contentSecondary, fontSize: DSFont.cardUnit }}>{unit}</Text>}
      </View>
    </GlassCard>
  );
}

/** Labelled text input row for forms. */
export function InputRow({ label, ...input }: { label: string } & TextInputProps) {
  const { colors } = useTheme();
  return (
    <View style={styles.row}>
      <Text style={[styles.rowTitle, styles.rowText, { color: colors.contentPrimary }]}>{label}</Text>
      <TextInput
        placeholderTextColor={colors.contentTertiary}
        selectionColor={colors.accent}
        {...input}
        style={[styles.input, { color: colors.contentPrimary, backgroundColor: colors.surface2, borderColor: colors.glassEdge }, input.style]}
      />
    </View>
  );
}

/** Surface for bottom sheets and modals: glass, rounded top, grab handle. */
export function SheetSurface({ children, style }: { children: React.ReactNode; style?: StyleProp<ViewStyle> }) {
  const { colors } = useTheme();
  return (
    <View style={[styles.sheet, { backgroundColor: colors.canvasElevated, borderColor: colors.glassEdgeHi }, style]}>
      <View style={[styles.grab, { backgroundColor: colors.glassEdgeHi }]} />
      {children}
    </View>
  );
}

/** Modal bottom sheet: dimmed backdrop (tap to close), keyboard avoidance and the shared glass sheet surface. */
export function SheetModal({ visible = true, onClose, children }: { visible?: boolean; onClose: () => void; children: React.ReactNode }) {
  const { colors } = useTheme();
  const insets = useSafeAreaInsets();
  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={onClose}>
      <KeyboardAvoidingView behavior={Platform.OS === "ios" ? "padding" : undefined} style={[styles.backdrop, { backgroundColor: withAlpha(colors.canvas, 0.7) }]}>
        <Pressable style={{ flex: 1 }} onPress={onClose} accessibilityLabel="close" />
        <SheetSurface style={{ paddingBottom: insets.bottom + DSSpace.s5 }}>{children}</SheetSurface>
      </KeyboardAvoidingView>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, justifyContent: "flex-end" },
  sectionHeader: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", paddingHorizontal: DSSpace.s1, marginBottom: DSSpace.s2 },
  sectionTitle: { fontSize: DSFont.caption + 1, fontWeight: "700", textTransform: "uppercase", letterSpacing: 0.8 },
  hint: { fontSize: DSFont.caption, paddingHorizontal: DSSpace.s2, paddingTop: DSSpace.s2 },
  row: { flexDirection: "row", alignItems: "center", gap: DSSpace.s3, paddingHorizontal: DSSpace.s3, paddingVertical: DSSpace.s3, minHeight: DSSpace.minTouch },
  rowText: { flex: 1 },
  rowTitle: { fontSize: 15, fontWeight: "500" },
  rowSub: { fontSize: DSFont.caption + 1, marginTop: 2 },
  rowValue: { fontSize: 15 },
  chip: { flexDirection: "row", alignItems: "center", gap: 6, paddingHorizontal: 14, height: 34, borderRadius: DSRadius.chip, borderWidth: 1, shadowRadius: 8, shadowOffset: { width: 0, height: 0 } },
  chipText: { fontSize: DSFont.label, fontWeight: "600" },
  groupRow: { paddingHorizontal: DSSpace.s3, paddingVertical: DSSpace.s3 },
  chips: { flexDirection: "row", gap: DSSpace.s2 },
  btn: { flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 8, paddingHorizontal: DSSpace.s5, borderRadius: DSRadius.chip, borderWidth: 1 },
  btnText: { fontWeight: "700" },
  empty: { alignItems: "center", gap: DSSpace.s2, paddingVertical: DSSpace.s7, paddingHorizontal: DSSpace.s5 },
  emptyIcon: { width: 56, height: 56, borderRadius: 28, borderWidth: 1, alignItems: "center", justifyContent: "center", marginBottom: DSSpace.s1 },
  panelHead: { flexDirection: "row", alignItems: "center", gap: DSSpace.s2, marginBottom: DSSpace.s3 },
  panelIcon: { width: 32, height: 32, borderRadius: 9, alignItems: "center", justifyContent: "center" },
  panelTitle: { fontSize: DSFont.title, fontWeight: "700", flex: 1 },
  panelChip: { paddingHorizontal: 9, paddingVertical: 4, borderRadius: DSRadius.chip },
  statTop: { flexDirection: "row", alignItems: "center", gap: 6 },
  statValue: { flexDirection: "row", alignItems: "baseline", gap: 4, marginTop: 6 },
  input: { minWidth: 96, textAlign: "right", fontSize: 15, paddingHorizontal: DSSpace.s3, paddingVertical: DSSpace.s2, borderRadius: DSRadius.segmentTile, borderWidth: 1 },
  sheet: { borderTopLeftRadius: DSRadius.card, borderTopRightRadius: DSRadius.card, borderWidth: StyleSheet.hairlineWidth, padding: DSSpace.s5, paddingTop: DSSpace.s3, gap: DSSpace.s3 },
  grab: { alignSelf: "center", width: 40, height: 4, borderRadius: 2, marginBottom: DSSpace.s2 },
});
