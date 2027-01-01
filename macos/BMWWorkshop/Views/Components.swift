import SwiftUI
import Charts
import AppKit

// MARK: Stats

struct StatDelta {
    var text: String
    var tone: Tone
    var up: Bool
}

struct Sparkline: View {
    let values: [Double]
    var tone: Tone = .accent

    init(_ values: [Double], tone: Tone = .accent) { (self.values, self.tone) = (values, tone) }

    var body: some View {
        if values.count >= 2 {
            Chart(Array(values.enumerated()), id: \.offset) { i, v in
                AreaMark(x: .value("i", i), y: .value("v", v))
                    .foregroundStyle(LinearGradient(colors: [tone.color.opacity(0.25), tone.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("i", i), y: .value("v", v))
                    .foregroundStyle(tone.color)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 28)
        }
    }
}

struct StatCard: View {
    let label: String
    let value: String
    var unit: String?
    var icon: String?
    var tone: Tone = .neutral
    var delta: StatDelta?
    var samples: [Double] = []
    var footnote: String?
    var hero = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.micro).foregroundStyle(Theme.textSecondary).lineLimit(2)
                Spacer(minLength: 4)
                if let icon { Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.textTertiary) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(hero ? .system(size: 40, weight: .semibold, design: .rounded).monospacedDigit() : .kpi)
                    .lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled)
                    .contentTransition(.numericText())
                if let unit { Text(unit).font(.system(size: 13)).foregroundStyle(Theme.textSecondary) }
                if let delta {
                    Badge(delta.text, icon: delta.up ? "arrow.up.right" : "arrow.down.right", tone: delta.tone)
                }
            }
            Sparkline(samples, tone: tone.isNeutral ? .accent : tone)
            if let footnote { Text(footnote).font(.micro).foregroundStyle(Theme.textTertiary) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .surface(tone.isNeutral ? nil : tone)
    }
}

extension Tone {
    var isNeutral: Bool { if case .neutral = self { true } else { false } }
}

// MARK: Bento

private struct BentoSpan: LayoutValueKey { static let defaultValue = 1 }

extension View {
    func bentoSpan(_ columns: Int) -> some View { layoutValue(key: BentoSpan.self, value: columns) }
}

struct BentoGrid<Content: View>: View {
    var minColumn: CGFloat = 200
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    init(minColumn: CGFloat = 200, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        (self.minColumn, self.spacing, self.content) = (minColumn, spacing, content())
    }

    var body: some View { BentoLayout(minColumn: minColumn, spacing: spacing) { content } }
}

struct BentoLayout: Layout {
    var minColumn: CGFloat
    var spacing: CGFloat

    private func columns(_ width: CGFloat) -> Int { max(1, Int((width + spacing) / (minColumn + spacing))) }

    private struct Placement { var index: Int; var col: Int; var span: Int }

    private func rows(_ subviews: Subviews, cols: Int) -> [[Placement]] {
        var out: [[Placement]] = [[]]
        var used = 0
        for (i, sv) in subviews.enumerated() {
            let span = min(max(1, sv[BentoSpan.self]), cols)
            if used + span > cols { out.append([]); used = 0 }
            out[out.count - 1].append(Placement(index: i, col: used, span: span))
            used += span
        }
        return out.filter { !$0.isEmpty }
    }

    private func layout(width: CGFloat, subviews: Subviews) -> (heights: [CGFloat], cols: Int, colW: CGFloat, rows: [[Placement]]) {
        let cols = columns(width)
        let colW = (width - spacing * CGFloat(cols - 1)) / CGFloat(cols)
        let r = rows(subviews, cols: cols)
        let heights = r.map { row in
            row.map { p in
                subviews[p.index].sizeThatFits(.init(width: colW * CGFloat(p.span) + spacing * CGFloat(p.span - 1), height: nil)).height
            }.max() ?? 0
        }
        return (heights, cols, colW, r)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var width = proposal.width ?? .infinity
        if !width.isFinite { width = 3 * minColumn + 2 * spacing }
        let l = layout(width: width, subviews: subviews)
        return CGSize(width: width, height: l.heights.reduce(0, +) + spacing * CGFloat(max(0, l.heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let l = layout(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (ri, row) in l.rows.enumerated() {
            for p in row {
                let w = l.colW * CGFloat(p.span) + spacing * CGFloat(p.span - 1)
                subviews[p.index].place(at: CGPoint(x: bounds.minX + CGFloat(p.col) * (l.colW + spacing), y: y),
                                        anchor: .topLeading, proposal: .init(width: w, height: l.heights[ri]))
            }
            y += l.heights[ri] + spacing
        }
    }
}

// MARK: Tabs, filters, search

struct SegmentedTabs<Value: Hashable>: View {
    struct Item {
        var value: Value
        var title: String
        var icon: String?
        var count: Int?
    }

    @Binding var selection: Value
    let items: [Item]
    @Namespace private var ns

    init(selection: Binding<Value>, items: [Item]) { (_selection, self.items) = (selection, items) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in segment(items[i]) }
        }
        .padding(3)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func segment(_ item: Item) -> some View {
        let on = item.value == selection
        return Button { withAnimation(Theme.Motion.snappy) { selection = item.value } } label: {
            HStack(spacing: 5) {
                if let icon = item.icon { Image(systemName: icon).font(.system(size: 11)) }
                Text(item.title).font(.system(size: 12, weight: on ? .semibold : .medium))
                if let count = item.count { Badge("\(count)") }
            }
            .foregroundStyle(on ? Color.primary : Theme.textSecondary)
            .padding(.horizontal, 10).frame(height: 26)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.surfaceRaised)
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "seg", in: ns, isSource: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct FilterMenuChip: View {
    let title: String
    @Binding var selection: String
    let options: [(value: String, label: String)]

    init(_ title: String, selection: Binding<String>, options: [(value: String, label: String)]) {
        (self.title, _selection, self.options) = (title, selection, options)
    }

    var body: some View {
        if selection.isEmpty {
            Menu {
                ForEach(options, id: \.value) { o in Button(o.label) { selection = o.value } }
            } label: {
                Text("+ \(title)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 10).frame(height: 26)
                    .overlay(Capsule().strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        } else {
            HStack(spacing: 6) {
                Text("\(title): \(options.first { $0.value == selection }?.label ?? selection)")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent).lineLimit(1)
                Button { selection = "" } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .accessibilityLabel(s("Clear filter", "Filtreyi temizle"))
            }
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Tone.accent.soft))
            .overlay(Capsule().strokeBorder(Tone.accent.stroke))
        }
    }
}

struct ToggleChip: View {
    let title: String
    var icon: String?
    @Binding var isOn: Bool

    init(_ title: String, icon: String? = nil, isOn: Binding<Bool>) { (self.title, self.icon, _isOn) = (title, icon, isOn) }

    var body: some View {
        Button { withAnimation(Theme.Motion.snappy) { isOn.toggle() } } label: {
            HStack(spacing: 5) {
                if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                else if let icon { Image(systemName: icon).font(.system(size: 11)) }
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isOn ? Theme.accent : Theme.textSecondary)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(isOn ? Tone.accent.soft : .clear))
            .overlay(Capsule().strokeBorder(isOn ? Tone.accent.stroke : Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct FilterBar<Chips: View>: View {
    var onClear: (() -> Void)?
    @ViewBuilder let chips: Chips

    init(onClear: (() -> Void)?, @ViewBuilder chips: () -> Chips) { (self.onClear, self.chips) = (onClear, chips()) }

    var body: some View {
        HStack(spacing: 8) {
            chips
            if let onClear {
                Button(s("Clear filters", "Filtreleri temizle"), action: onClear).appButton(.ghost)
            }
            Spacer(minLength: 0)
        }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    init(_ prompt: String, text: Binding<String>) { (self.prompt, _text) = (prompt, text) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary) }
                    .buttonStyle(.plain).accessibilityLabel(s("Clear", "Temizle"))
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.accent, lineWidth: focused ? 2 : 0))
    }
}

// MARK: Lists

struct RowGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
        VStack(spacing: 0) { content }
            .padding(.top, -1)
            .clipShape(shape)
            .frame(maxWidth: .infinity)
            .surface()
    }
}

struct ListRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var iconTone: Tone = .neutral
    var mono = false
    var selected = false
    var action: (() -> Void)?
    @ViewBuilder let trailing: Trailing
    @State private var hover = false

    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconTone: Tone = .neutral, mono: Bool = false,
         selected: Bool = false, action: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) {
        (self.title, self.subtitle, self.icon, self.iconTone, self.mono, self.selected, self.action, self.trailing) =
            (title, subtitle, icon, iconTone, mono, selected, action, trailing())
    }

    var body: some View {
        if let action { Button(action: action) { rowBody }.buttonStyle(.plain).onHover { hover = $0 } } else { rowBody }
    }

    private var rowBody: some View {
        HStack(spacing: 10) {
            if let icon { IconTile(icon, tone: iconTone, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(mono ? .mono : .system(size: 13)).lineLimit(2)
                if let subtitle { Text(subtitle).font(.secondary).foregroundStyle(Theme.textSecondary).lineLimit(2) }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Tone.accent.soft : action != nil && hover ? Theme.surfaceSunken : .clear)
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Theme.accent).frame(width: 3) } }
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension ListRow where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconTone: Tone = .neutral, mono: Bool = false,
         selected: Bool = false, action: (() -> Void)? = nil) {
        self.init(title, subtitle: subtitle, icon: icon, iconTone: iconTone, mono: mono, selected: selected, action: action) { EmptyView() }
    }
}

struct KeyValueGrid: View {
    let items: [(String, String)]
    var columns = 2

    init(_ items: [(String, String)], columns: Int = 2) { (self.items, self.columns) = (items, columns) }

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r].indices, id: \.self) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rows[r][c].0).font(.micro).foregroundStyle(Theme.textSecondary)
                            Text(rows[r][c].1).font(.system(size: 13, weight: .medium)).monospacedDigit().textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }
}

struct SplitPane<List: View, Detail: View>: View {
    var listWidth: CGFloat = 300
    @ViewBuilder let list: List
    @ViewBuilder let detail: Detail

    init(listWidth: CGFloat = 300, @ViewBuilder list: () -> List, @ViewBuilder detail: () -> Detail) {
        (self.listWidth, self.list, self.detail) = (listWidth, list(), detail())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            list.frame(width: listWidth)
            detail.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SelectableCard<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
        Button(action: action) {
            content
                .padding(Theme.Space.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(isSelected ? Tone.accent.soft.opacity(0.5) : .clear))
                .surface()
                .overlay(shape.strokeBorder(isSelected ? Theme.accent : hover ? Theme.borderStrong : .clear, lineWidth: isSelected ? 1.5 : 1))
                .overlay(alignment: .topTrailing) {
                    if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).padding(8) }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: Steps, code, diff

struct StepIndicator: View {
    let steps: [String]
    let current: Int

    init(_ steps: [String], current: Int) { (self.steps, self.current) = (steps, current) }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(steps.indices, id: \.self) { i in
                let n = i + 1
                circle(n)
                Text(steps[i]).font(.system(size: 12, weight: n == current ? .semibold : .regular))
                    .foregroundStyle(n > current ? Theme.textTertiary : Color.primary)
                if i < steps.count - 1 {
                    Rectangle().fill(n < current ? Theme.accent : Theme.border).frame(height: 2).frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder private func circle(_ n: Int) -> some View {
        ZStack {
            if n < current {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            } else if n == current {
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
                Text("\(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            } else {
                Circle().fill(Theme.surfaceSunken)
                Text("\(n)").font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(width: 22, height: 22)
    }
}

struct CodeBlock: View {
    let text: String
    var caption: String?

    init(_ text: String, caption: String? = nil) { (self.text, self.caption) = (text, caption) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let caption { Text(caption).font(.micro).foregroundStyle(Theme.textSecondary) }
            Text(text).font(.mono).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).padding(.trailing, 24)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    } label: { Image(systemName: "doc.on.doc").font(.system(size: 11)) }
                        .appButton(.ghost).padding(2).accessibilityLabel(s("Copy", "Kopyala"))
                }
        }
    }
}

struct ByteDiff: View {
    let old: [UInt8]
    let new: [UInt8]
    let highlight: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("−", old, .bad)
            line("+", new, .good)
        }
    }

    private func line(_ sign: String, _ bytes: [UInt8], _ tone: Tone) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(sign).font(.mono).foregroundStyle(tone.color).frame(width: 12)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 2), count: 16), alignment: .leading, spacing: 2) {
                ForEach(bytes.indices, id: \.self) { i in
                    Text(String(format: "%02X", bytes[i])).font(.mono).frame(width: 24, height: 20)
                        .background(highlight.contains(i) ? tone.soft : .clear, in: RoundedRectangle(cornerRadius: 4))
                }
            }
        }
    }
}

struct SkeletonList: View {
    var rows = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        RowGroup {
            ForEach(0..<rows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    bar(0.6, 12)
                    bar(0.35, 9)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
        .opacity(dim ? 0.45 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
        .onAppear { dim = true }
        .accessibilityHidden(true)
    }

    private func bar(_ f: CGFloat, _ h: CGFloat) -> some View {
        GeometryReader { g in Capsule().fill(Theme.surfaceSunken).frame(width: g.size.width * f, height: h) }.frame(height: h)
    }
}
