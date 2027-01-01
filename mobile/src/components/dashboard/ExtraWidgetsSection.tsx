import React, { useState } from "react";
import { View, Text, ScrollView, StyleSheet, Pressable } from "react-native";
import { useTranslation } from "react-i18next";
import { MaterialCommunityIcons } from "@expo/vector-icons";
import { useTheme } from "@/design/theme";
import { DSSpace, brandPrimary } from "@/design/tokens";
import { useDashboardLayout } from "@/core/dashboard/dashboardLayoutStore";
import { packedRows, hideWidget, ALL_PRESETS, type DashboardWidgetItem } from "@/core/dashboard/dashboardLayout";
import { DashboardWidgetView } from "@/components/DashboardWidgetView";
import { useClusterDesign } from "@/core/dashboard/clusterDesignStore";
import { DashboardWidgetGallery } from "@/components/DashboardWidgetGallery";

export function ExtraWidgetsSection() {
  const { t } = useTranslation();
  const { colors } = useTheme();
  const layout = useDashboardLayout((s) => s.layout);
  const setLayout = useDashboardLayout((s) => s.setLayout);
  const applyPreset = useDashboardLayout((s) => s.applyPreset);
  const widgetsExpanded = useClusterDesign((s) => s.widgetsExpanded);
  const setWidgetsExpanded = useClusterDesign((s) => s.setWidgetsExpanded);
  const [isEditing, setIsEditing] = useState(false);
  const [galleryOpen, setGalleryOpen] = useState(false);
  const rows = packedRows(layout);

  return (
    <>
      <View style={styles.widgetsHeader}>
        <Text style={[styles.widgetsTitle, { color: colors.contentPrimary }]}>{t("dashboard.widgets.title")}</Text>
        <View style={{ flexDirection: "row", alignItems: "center", gap: DSSpace.s2 }}>
          {widgetsExpanded && (
            <Pressable onPress={() => setIsEditing((v) => !v)} hitSlop={8}>
              <Text style={{ color: brandPrimary, fontWeight: "600" }}>
                {isEditing ? t("dashboard.doneEditing") : t("dashboard.editLayout")}
              </Text>
            </Pressable>
          )}
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={t(widgetsExpanded ? "dashboard.widgets.hide" : "dashboard.widgets.show")}
            onPress={() => {
              if (widgetsExpanded) setIsEditing(false);
              setWidgetsExpanded(!widgetsExpanded);
            }}
            style={styles.widgetsToggle}
          >
            <MaterialCommunityIcons name={widgetsExpanded ? "chevron-up" : "chevron-down"} size={24} color={colors.contentSecondary} />
          </Pressable>
        </View>
      </View>

      {isEditing && widgetsExpanded && (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.presetRow}>
          {ALL_PRESETS.map((preset) => (
            <Pressable
              key={preset}
              onPress={() => applyPreset(preset)}
              style={[styles.presetChip, { backgroundColor: preset === layout.preset ? brandPrimary : colors.surface2 }]}
            >
              <Text style={{ color: preset === layout.preset ? "#fff" : colors.contentPrimary, fontSize: 12, fontWeight: "600" }}>
                {t(`dashboard.preset.${preset}`)}
              </Text>
            </Pressable>
          ))}
        </ScrollView>
      )}

      <View style={{ paddingHorizontal: DSSpace.screenEdge, gap: DSSpace.cardGap }}>
        {widgetsExpanded && rows.map((row) => (
          <Row
            key={rowKeyFor(row)}
            row={row}
            isEditing={isEditing}
            onRemove={(kind) => setLayout(hideWidget(layout, kind))}
          />
        ))}
        {widgetsExpanded && isEditing && (
          <Pressable onPress={() => setGalleryOpen(true)} style={[styles.addRow, { borderColor: colors.hairline }]}>
            <MaterialCommunityIcons name="plus" size={18} color={brandPrimary} />
            <Text style={{ color: brandPrimary, fontWeight: "600", marginLeft: 6 }}>{t("dashboard.gallery")}</Text>
          </Pressable>
        )}
      </View>

      <DashboardWidgetGallery
        visible={galleryOpen}
        layout={layout}
        onAdd={(kind) => setLayout({ ...layout, items: [...layout.items, { id: kind, size: "small" }], isCustomized: true })}
        onClose={() => setGalleryOpen(false)}
      />
    </>
  );
}

function rowKeyFor(row: ReturnType<typeof packedRows>[number]): string {
  if (row.kind === "dualHero") return `dual-${row.a.id}-${row.b.id}`;
  if (row.kind === "hero") return `hero-${row.item.id}`;
  return `pair-${row.a.id}-${row.b?.id ?? "none"}`;
}

function Row({
  row,
  isEditing,
  onRemove,
}: {
  row: ReturnType<typeof packedRows>[number];
  isEditing: boolean;
  onRemove: (kind: DashboardWidgetItem["id"]) => void;
}) {
  if (row.kind === "dualHero") {
    return (
      <View style={styles.rowDual}>
        <EditableCell isEditing={isEditing} onRemove={() => onRemove(row.a.id)}>
          <DashboardWidgetView item={row.a} placement="heroDual" isEditing={isEditing} />
        </EditableCell>
        <EditableCell isEditing={isEditing} onRemove={() => onRemove(row.b.id)}>
          <DashboardWidgetView item={row.b} placement="heroDual" isEditing={isEditing} />
        </EditableCell>
      </View>
    );
  }
  if (row.kind === "hero") {
    return (
      <EditableCell isEditing={isEditing} onRemove={() => onRemove(row.item.id)}>
        <DashboardWidgetView item={row.item} placement="heroFull" isEditing={isEditing} />
      </EditableCell>
    );
  }
  return (
    <View style={styles.rowPair}>
      <EditableCell isEditing={isEditing} onRemove={() => onRemove(row.a.id)}>
        <DashboardWidgetView item={row.a} placement="gridCell" isEditing={isEditing} />
      </EditableCell>
      {row.b ? (
        <EditableCell isEditing={isEditing} onRemove={() => onRemove((row.b as DashboardWidgetItem).id)}>
          <DashboardWidgetView item={row.b as DashboardWidgetItem} placement="gridCell" isEditing={isEditing} />
        </EditableCell>
      ) : (
        <View style={{ flex: 1 }} />
      )}
    </View>
  );
}

function EditableCell({
  isEditing,
  onRemove,
  children,
}: {
  isEditing: boolean;
  onRemove: () => void;
  children: React.ReactNode;
}) {
  return (
    <View style={{ flex: 1 }}>
      {children}
      {isEditing && (
        <Pressable onPress={onRemove} style={styles.removeBadge} hitSlop={8}>
          <MaterialCommunityIcons name="minus-circle" size={24} color="#D22C2E" />
        </Pressable>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  widgetsHeader: {
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "space-between",
    paddingHorizontal: DSSpace.screenEdge,
    marginBottom: DSSpace.s2,
  },
  widgetsTitle: { fontSize: 20, fontWeight: "700" },
  widgetsToggle: { minWidth: DSSpace.minTouch, minHeight: DSSpace.minTouch, alignItems: "center", justifyContent: "center" },
  presetRow: { gap: 6, paddingHorizontal: DSSpace.screenEdge, paddingBottom: DSSpace.s3 },
  presetChip: { paddingHorizontal: 12, paddingVertical: 6, borderRadius: 999 },
  rowDual: { flexDirection: "row", gap: DSSpace.cardGap },
  rowPair: { flexDirection: "row", gap: DSSpace.cardGap },
  removeBadge: { position: "absolute", top: -6, right: -6, backgroundColor: "#fff", borderRadius: 12 },
  addRow: {
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    padding: DSSpace.cardPadding,
    borderRadius: 16,
    borderWidth: StyleSheet.hairlineWidth,
    borderStyle: "dashed",
  },
});
