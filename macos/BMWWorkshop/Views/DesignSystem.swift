import SwiftUI
import AppKit

extension Color {
    init(light: UInt32, dark: UInt32) {
        func ns(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
        let l = ns(light), d = ns(dark)
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l
        })
    }
}

enum Theme {
    static let canvas = Color(light: 0xF4F4F6, dark: 0x0C0C0E)
    static let surface = Color(light: 0xFFFFFF, dark: 0x151518)
    static let surfaceRaised = Color(light: 0xFAFAFB, dark: 0x1C1C20)
    static let surfaceSunken = Color(light: 0xEFEFF2, dark: 0x0F0F12)
    static let border = Color(light: 0xE4E4E7, dark: 0x27272B)
    static let borderStrong = Color(light: 0xD4D4D8, dark: 0x3A3A41)
    static let textSecondary = Color(light: 0x52525B, dark: 0xA1A1AA)
    static let textTertiary = Color(light: 0xA1A1AA, dark: 0x71717A)
    static let accent = Color(light: 0x1C69D4, dark: 0x4C8DF6)
    static let good = Color(light: 0x16A34A, dark: 0x22C55E)
    static let warn = Color(light: 0xD97706, dark: 0xF59E0B)
    static let bad = Color(light: 0xDC2626, dark: 0xEF4444)

    static let contentMaxWidth: CGFloat = 1400
    enum Space {
        static let xs: CGFloat = 4, sm: CGFloat = 8, md: CGFloat = 12, lg: CGFloat = 16, xl: CGFloat = 20, xxl: CGFloat = 24, xxxl: CGFloat = 32
    }
    enum Radius {
        static let sm: CGFloat = 8, md: CGFloat = 12, lg: CGFloat = 16, xl: CGFloat = 22
    }
    enum Motion {
        static let snappy = Animation.snappy(duration: 0.25)
        static let smooth = Animation.smooth(duration: 0.35)
    }
}

enum Palette {
    static let accent = Theme.accent
    static let good = Theme.good
    static let warn = Theme.warn
    static let bad = Theme.bad
}

enum Tone: Sendable {
    case neutral, accent, good, warn, bad, custom(Color)

    var color: Color {
        switch self {
        case .neutral: Theme.textSecondary
        case .accent: Theme.accent
        case .good: Theme.good
        case .warn: Theme.warn
        case .bad: Theme.bad
        case .custom(let c): c
        }
    }
    var soft: Color { color.opacity(0.14) }
    var stroke: Color { color.opacity(0.30) }
    var symbol: String {
        switch self {
        case .neutral, .accent: "info.circle.fill"
        case .good: "checkmark.circle.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .bad: "xmark.octagon.fill"
        case .custom: "circle.fill"
        }
    }
}

extension Font {
    static let pageTitle = Font.system(size: 26, weight: .bold)
    static let sectionTitle = Font.system(size: 15, weight: .semibold)
    static let cardTitle = Font.system(size: 13, weight: .semibold)
    static let kpi = Font.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit()
    static let kpiHero = Font.system(size: 64, weight: .bold, design: .rounded).monospacedDigit()
    static let secondary = Font.system(size: 12)
    static let micro = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 11.5, design: .monospaced)
}

extension EnvironmentValues {
    /// Jumps to the Connect screen.
    @Entry var goConnect: @MainActor @Sendable () -> Void = {}
}

// MARK: Surfaces

private struct Surface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let tone: Tone?
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let light = scheme == .light
        content
            .background(shape.fill(Theme.surface))
            .background { if let tone { shape.fill(tone.soft.opacity(0.5)) } }
            .overlay(shape.strokeBorder(tone?.stroke ?? (contrast == .increased ? Theme.borderStrong : Theme.border), lineWidth: 1))
            .shadow(color: .black.opacity(light ? 0.04 : 0), radius: 1, y: 1)
            .shadow(color: .black.opacity(light ? 0.06 : 0), radius: 10, y: 4)
    }
}

private struct Glass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    let tint: Color?
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduce {
            content.background(shape.fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(shape.strokeBorder(tint ?? Color(nsColor: .separatorColor)))
        } else if #available(macOS 26, *) {
            content.glassEffect(tint.map { .regular.tint($0.opacity(0.22)) } ?? .regular, in: shape)
        } else {
            content.background(shape.fill(.regularMaterial))
                .background(shape.fill((tint ?? .clear).opacity(0.18)))
                .overlay(shape.strokeBorder(tint?.opacity(0.5) ?? Color.primary.opacity(0.1)))
        }
    }
}

enum ButtonKind { case primary, secondary, destructive, ghost, dangerOutline }

private struct AppButtonStyle: ButtonStyle {
    let kind: ButtonKind
    let large: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: large ? 36 : 30)
            .background(shape.fill(fill))
            .overlay(shape.fill(Color.black.opacity(pressed ? 0.08 : 0)))
            .overlay(shape.strokeBorder(stroke, lineWidth: 1))
            .contentShape(shape)
            .scaleEffect(pressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hover = $0 }
    }

    private var foreground: Color {
        switch kind {
        case .primary, .destructive: .white
        case .secondary, .ghost: .primary
        case .dangerOutline: Theme.bad
        }
    }
    private var fill: Color {
        switch kind {
        case .primary: Theme.accent
        case .secondary: Theme.surfaceRaised
        case .destructive: Theme.bad
        case .ghost: hover ? Theme.surfaceSunken : .clear
        case .dangerOutline: .clear
        }
    }
    private var stroke: Color {
        switch kind {
        case .secondary: Theme.border
        case .dangerOutline: Tone.bad.stroke
        default: .clear
        }
    }
}

extension View {
    func surface(_ tone: Tone? = nil, radius: CGFloat = Theme.Radius.lg) -> some View { modifier(Surface(tone: tone, radius: radius)) }
    func glass(_ tint: Color? = nil, radius: CGFloat = 18) -> some View { modifier(Glass(tint: tint, radius: radius)) }
    func appButton(_ kind: ButtonKind = .secondary, large: Bool = false) -> some View {
        buttonStyle(AppButtonStyle(kind: kind, large: large))
    }
    func glassButton(prominent: Bool = false) -> some View { appButton(prominent ? .primary : .secondary) }
}

/// Plain canvas with a faint accent glow.
struct Backdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Theme.canvas
            if !reduce {
                RadialGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.08 : 0.05), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 560)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: Layout

struct Page<Content: View>: View {
    var maxWidth: CGFloat = Theme.contentMaxWidth
    @ViewBuilder let content: Content

    init(maxWidth: CGFloat = Theme.contentMaxWidth, @ViewBuilder content: () -> Content) {
        self.maxWidth = maxWidth
        self.content = content()
    }

    var body: some View {
        scroll
    }

    @ViewBuilder private var scroll: some View {
        let sv = ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) { content }
                .padding(Theme.Space.xxl)
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        }
        if #available(macOS 26, *) { sv.scrollEdgeEffectStyle(.soft, for: .top) } else { sv }
    }
}

struct IconTile: View {
    let symbol: String
    var tone: Tone = .accent
    var size: CGFloat = 28

    init(_ symbol: String, tone: Tone = .accent, size: CGFloat = 28) {
        (self.symbol, self.tone, self.size) = (symbol, tone, size)
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: size, height: size)
            .background(tone.soft, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    var subtitle: String?
    var icon: String?
    @ViewBuilder let actions: Actions

    init(_ title: String, subtitle: String? = nil, icon: String? = nil, @ViewBuilder actions: () -> Actions) {
        (self.title, self.subtitle, self.icon, self.actions) = (title, subtitle, icon, actions())
    }

    var body: some View {
        HStack(spacing: Theme.Space.md) {
            if let icon { IconTile(icon, size: 36) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pageTitle)
                if let subtitle { Text(subtitle).font(.secondary).foregroundStyle(Theme.textSecondary) }
            }
            Spacer(minLength: Theme.Space.md)
            actions
        }
        .padding(.bottom, Theme.Space.xs)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1).offset(y: Theme.Space.xs) }
        .padding(.bottom, Theme.Space.xs)
    }
}

extension PageHeader where Actions == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil) {
        self.init(title, subtitle: subtitle, icon: icon) { EmptyView() }
    }
}

struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var count: Int?
    @ViewBuilder let trailing: Trailing

    init(_ title: String, subtitle: String? = nil, count: Int? = nil, @ViewBuilder trailing: () -> Trailing) {
        (self.title, self.subtitle, self.count, self.trailing) = (title, subtitle, count, trailing())
    }

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: Theme.Space.sm) {
                    Text(title).font(.sectionTitle)
                    if let count { Badge("\(count)") }
                }
                if let subtitle { Text(subtitle).font(.secondary).foregroundStyle(Theme.textSecondary) }
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, count: Int? = nil) {
        self.init(title, subtitle: subtitle, count: count) { EmptyView() }
    }
}

struct Card<Content: View, Accessory: View>: View {
    var title: String?
    var subtitle: String?
    var icon: String?
    var tint: Color?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    init(title: String? = nil, subtitle: String? = nil, icon: String? = nil, tint: Color? = nil,
         @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        (self.title, self.subtitle, self.icon, self.tint) = (title, subtitle, icon, tint)
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            if title != nil || icon != nil { header }
            content
        }
        .padding(Theme.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(tint.map(Tone.custom))
    }

    private var header: some View {
        HStack(spacing: Theme.Space.sm) {
            if let icon { IconTile(icon, tone: tint.map(Tone.custom) ?? .accent) }
            VStack(alignment: .leading, spacing: 1) {
                if let title { Text(title).font(.cardTitle) }
                if let subtitle { Text(subtitle).font(.secondary).foregroundStyle(Theme.textSecondary) }
            }
            Spacer(minLength: 0)
            accessory
        }
    }
}

extension Card where Accessory == EmptyView {
    init(title: String? = nil, subtitle: String? = nil, icon: String? = nil, tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, icon: icon, tint: tint, accessory: { EmptyView() }, content: content)
    }
}

// MARK: Badges and callouts

enum BadgeStyle { case soft, outline, solid }

struct StatusDot: View {
    let tone: Tone
    var pulse = false
    var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        Circle().fill(tone.color).frame(width: size, height: size)
            .overlay {
                if pulse && !reduceMotion {
                    Circle().stroke(tone.color, lineWidth: 1.5)
                        .scaleEffect(on ? 2.2 : 1).opacity(on ? 0 : 0.8)
                        .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: on)
                }
            }
            .onAppear { on = true }
            .accessibilityHidden(true)
    }
}

struct Badge: View {
    let text: String
    var icon: String?
    var tone: Tone = .neutral
    var style: BadgeStyle = .soft
    var dot = false

    init(_ text: String, icon: String? = nil, tone: Tone = .neutral, style: BadgeStyle = .soft, dot: Bool = false) {
        (self.text, self.icon, self.tone, self.style, self.dot) = (text, icon, tone, style, dot)
    }

    var body: some View {
        HStack(spacing: 5) {
            if dot { StatusDot(tone: tone, size: 6) }
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.micro)
        .foregroundStyle(style == .solid ? Color.white : tone.color)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Capsule().fill(style == .solid ? tone.color : style == .soft ? tone.soft : .clear))
        .overlay(Capsule().strokeBorder(style == .outline ? tone.stroke : .clear, lineWidth: 1))
        .fixedSize()
    }
}

struct Pill: View {
    let text: String
    var icon: String?
    let tint: Color

    var body: some View { Badge(text, icon: icon, tone: .custom(tint), dot: icon == nil) }
}

struct Callout<Actions: View>: View {
    let text: String
    var title: String?
    var tone: Tone = .accent
    var icon: String?
    @ViewBuilder let actions: Actions

    init(_ text: String, title: String? = nil, tone: Tone = .accent, icon: String? = nil, @ViewBuilder actions: () -> Actions) {
        (self.text, self.title, self.tone, self.icon, self.actions) = (text, title, tone, icon, actions())
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon ?? tone.symbol).foregroundStyle(tone.color)
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.cardTitle) }
                Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Spacer(minLength: 0)
            actions
        }
        .padding(.vertical, Theme.Space.md).padding(.trailing, Theme.Space.md).padding(.leading, Theme.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(tone.soft.opacity(0.6)))
        .overlay(alignment: .leading) { Rectangle().fill(tone.color).frame(width: 3) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(tone.stroke, lineWidth: 1))
    }
}

extension Callout where Actions == EmptyView {
    init(_ text: String, title: String? = nil, tone: Tone = .accent, icon: String? = nil) {
        self.init(text, title: title, tone: tone, icon: icon) { EmptyView() }
    }
}

struct Notice: View {
    let text: String
    var icon = "exclamationmark.triangle.fill"
    var tint = Palette.warn

    var body: some View { Callout(text, tone: .custom(tint), icon: icon) }
}

// MARK: Empty states

struct EmptyState<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Theme.Space.sm) {
            IconTile(icon, size: 44)
            Text(title).font(.sectionTitle)
            Text(message).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).frame(maxWidth: 420)
            actions
        }
        .padding(Theme.Space.xxxl)
        .frame(maxWidth: .infinity)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
            .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}

extension EmptyState where Actions == EmptyView {
    init(icon: String, title: String, message: String) {
        self.init(icon: icon, title: title, message: message) { EmptyView() }
    }
}

/// Shown on screens that need a car; stored data stays visible below it.
struct ConnectHint: View {
    @Environment(AppModel.self) private var model
    @Environment(\.goConnect) private var goConnect

    var body: some View {
        if !model.isConnected {
            Callout(s("Connect an adapter or the simulator to use this screen.",
                      "Bu ekranı kullanmak için bir adaptör veya simülatör bağlayın."),
                    title: s("No car connected", "Bağlı araç yok"), tone: .accent, icon: "cable.connector.slash") {
                Button(s("Go to Connect", "Bağlan ekranına git")) { goConnect() }.appButton(.primary)
            }
        }
    }
}

// MARK: Stats and rows

/// Label / value line inside a card.
struct Row: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) { (self.label, self.value) = (label, value) }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: Theme.Space.md)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var tint: Color?

    var body: some View { StatCard(label: label, value: value, tone: tint.map(Tone.custom) ?? .neutral) }
}

let tileColumns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

/// 270 degree ring used for the health score and the live gauges.
struct RingGauge: View {
    let fraction: Double
    let value: String
    let caption: String
    var tint = Palette.accent
    var size: CGFloat = 130

    var body: some View {
        let line = size * 0.08
        ZStack {
            arc(1).stroke(Theme.border, style: .init(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(135))
            arc(max(0, min(1, fraction))).stroke(
                AngularGradient(colors: [tint, .cyan], center: .center, startAngle: .degrees(0), endAngle: .degrees(270)),
                style: .init(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(135))
            VStack(spacing: 2) {
                Text(value).font(.system(size: size * 0.22, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(caption).font(.micro).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            .padding(line * 2)
            .minimumScaleFactor(0.5)
        }
        .frame(width: size, height: size)
        .animation(Theme.Motion.snappy, value: fraction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(value)
    }

    /// Unrotated arc; the gradient variant is rotated by the caller.
    private func arc(_ f: Double) -> some Shape {
        Circle().trim(from: 0, to: 0.75 * f)
    }
}

extension ConnectionState {
    @MainActor var text: String {
        switch self {
        case .disconnected: s("Disconnected", "Bağlı değil")
        case .connecting: s("Connecting...", "Bağlanıyor...")
        case .connected: s("Connected", "Bağlı")
        case .lost: s("Connection lost", "Bağlantı koptu")
        }
    }

    var tone: Tone {
        switch self {
        case .disconnected: .neutral
        case .connecting: .warn
        case .connected: .good
        case .lost: .bad
        }
    }

    var tint: Color { tone.color }
}
