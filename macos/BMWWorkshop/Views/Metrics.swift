import Charts
import DiagCore
import SwiftUI

/// How a value is drawn. Plain text appears only when there is no number.
enum MetricKind { case radial, bar, level, centered, trend, state }

struct MetricSpec {
    var kind: MetricKind
    var unit: String
    var min = 0.0
    var max = 100.0
    var digits = 1

    func fraction(_ v: Double) -> Double { Swift.max(0, Swift.min(1, (v - min) / (max - min))) }
    func text(_ v: Double) -> String { String(format: "%.\(digits)f", v) }
}

private func dial(_ unit: String, _ min: Double, _ max: Double, _ digits: Int = 0) -> MetricSpec { .init(kind: .radial, unit: unit, min: min, max: max, digits: digits) }
private func percent(_ kind: MetricKind = .bar) -> MetricSpec { .init(kind: kind, unit: "%") }
private func centered(_ unit: String, _ span: Double) -> MetricSpec { .init(kind: .centered, unit: unit, min: -span, max: span) }
private func trend(_ unit: String, _ digits: Int = 0) -> MetricSpec { .init(kind: .trend, unit: unit, digits: digits) }

extension MetricKey {
    var spec: MetricSpec {
        switch self {
        case .rpm: dial("rpm", 0, 8000)
        case .speedKmh: dial("km/h", 0, 260)
        case .coolantC, .coolantMode22C, .intercoolerC, .radiatorOutletC: dial("°C", -40, 130)
        case .oilTempC, .transmissionOilTempC: dial("°C", -40, 160)
        case .intakeAirC, .ambientC, .ambientMode22C: dial("°C", -40, 80)
        case .catalystC: dial("°C", -40, 1000)
        case .boostActualKpa, .boostSetpointKpa: dial("kPa", -100, 200)
        case .mapKpa: dial("kPa", 0, 300)
        case .baroKpa: dial("kPa", 50, 110)
        case .oilPressureBar: dial("bar", 0, 8, 1)
        case .fuelRailBar: dial("bar", 0, 250)
        case .lowPressureFuelBar: dial("bar", 0, 10, 1)
        case .fuelRailKpa: dial("kPa", 0, 25000)
        case .voltage, .alternatorVoltage: dial("V", 8, 16, 1)
        case .mafGs: dial("g/s", 0, 300, 1)
        case .mafKgh: dial("kg/h", 0, 1000)
        case .engineFuelRateLh: dial("L/h", 0, 50, 1)
        case .throttlePct, .throttleMode22Pct, .engineLoadPct, .pedalPct, .pedalMode22Pct: percent()
        case .fuelLevelPct, .batterySocPct: percent(.level)
        case .stftBank1, .stftBank2, .ltftBank1, .ltftBank2: centered("%", 25)
        case .timingAdvance, .timingMode22Deg: centered("°", 64)
        case .vanosIntakeDeg, .vanosExhaustDeg: dial("°", 0, 180, 1)
        case .runtimeS: trend("s")
        case .distanceSinceClearKm, .distanceWithMILKm: trend("km")
        }
    }

    @MainActor var title: String {
        func bank(_ key: String, _ n: Int) -> String { t(key) + " (" + s("bank", "sıra") + " \(n))" }
        return switch self {
        case .speedKmh: t("metric.speed")
        case .rpm: t("metric.rpm")
        case .coolantC: t("metric.coolant")
        case .fuelLevelPct: t("metric.fuelLevel")
        case .mafGs: t("metric.maf")
        case .mapKpa: t("metric.map")
        case .intakeAirC: t("metric.intakeAir")
        case .throttlePct: t("metric.throttle")
        case .engineLoadPct: t("metric.engineLoad")
        case .voltage: t("metric.voltage")
        case .engineFuelRateLh: s("Fuel Rate", "Yakıt Debisi")
        case .runtimeS: s("Run Time", "Çalışma Süresi")
        case .oilTempC: t("metric.oilTemp")
        case .transmissionOilTempC: t("metric.transmissionOilTemp")
        case .oilPressureBar: t("metric.oilPressure")
        case .boostSetpointKpa: t("metric.boostSetpoint")
        case .boostActualKpa: t("metric.boost")
        case .fuelRailBar: t("metric.fuelRail")
        case .radiatorOutletC: t("metric.radiatorOutlet")
        case .intercoolerC: t("metric.intercooler")
        case .mafKgh: t("metric.maf") + " (Mode 22)"
        case .vanosIntakeDeg: t("metric.vanosIntake")
        case .vanosExhaustDeg: t("metric.vanosExhaust")
        case .lowPressureFuelBar: t("metric.lowPressureFuel")
        case .alternatorVoltage: t("metric.alternatorVoltage")
        case .batterySocPct: t("metric.batterySoc")
        case .coolantMode22C: t("metric.coolant") + " (Mode 22)"
        case .throttleMode22Pct: t("metric.throttle") + " (Mode 22)"
        case .pedalMode22Pct: t("metric.pedal") + " (Mode 22)"
        case .timingMode22Deg: t("metric.ignitionAdvance") + " (Mode 22)"
        case .ambientMode22C: t("metric.ambient") + " (Mode 22)"
        case .baroKpa: s("Barometric Pressure", "Atmosfer Basıncı")
        case .ambientC: t("metric.ambient")
        case .stftBank1: bank("metric.fuelTrimShort", 1)
        case .ltftBank1: bank("metric.fuelTrimLong", 1)
        case .stftBank2: bank("metric.fuelTrimShort", 2)
        case .ltftBank2: bank("metric.fuelTrimLong", 2)
        case .catalystC: t("metric.catalyst")
        case .fuelRailKpa: t("metric.fuelRail") + " (Mode 01)"
        case .pedalPct: t("metric.pedal")
        case .timingAdvance: t("metric.ignitionAdvance")
        case .distanceSinceClearKm: s("Distance Since Clear", "Silmeden Beri Mesafe")
        case .distanceWithMILKm: s("Distance With MIL", "Arıza Lambasıyla Mesafe")
        }
    }

    /// Three missed polls of the slowest Mode 01 tier this value may sit in.
    var staleAfter: Double {
        switch self {
        case .rpm, .speedKmh, .engineFuelRateLh, .mafGs, .mapKpa, .intakeAirC, .coolantC, .throttlePct, .engineLoadPct, .fuelLevelPct, .voltage: staleAfterMs
        case .stftBank2, .ltftBank2, .fuelRailKpa, .runtimeS: 90_000
        default: 20_000
        }
    }
}

extension Mode22Def {
    var spec: MetricSpec {
        switch did {
        case 0x5881, 0x5833, 0x4424: return .init(kind: .state, unit: "", digits: 0)
        case 0x4a6c: return centered("%", 1)
        case 0x582c, 0x4a85: return trend(unit == "-" ? "" : unit, 3)
        case 0x583b: return .init(kind: .level, unit: "l", max: 70, digits: 0)
        case 0x460f: return percent(.level)
        case 0x5852, 0x4604: return centered("A", 200)
        case 0x5891: return centered("Nm", 300)
        default: break
        }
        return switch unit {
        case "°C": dial(unit, -40, group == "oil" || did == 0x4650 || did == 0x582e ? 160 : 130)
        case "hPa": dial(unit, 0, group == "oil" ? 8000 : 3000)
        case "kPa": dial(unit, 0, 1000)
        case "MPa": dial(unit, 0, 25, 2)
        case "V": dial(unit, 0, group == "ignition" ? 5 : 16, 2)
        case "%", "% DK": .init(kind: .bar, unit: unit)
        case "° KW": group == "ignition" ? centered(unit, 64) : dial(unit, 0, 180, 1)
        case "1/min": dial(unit, 0, did == 0x58ea ? 6000 : 8000)
        case "km/h": dial(unit, 0, 260)
        case "kg/h": dial(unit, 0, did == 0x4521 ? 100 : 1000, 1)
        case "mm": dial(unit, 0, 100, 1)
        default: trend(unit == "-" ? "" : unit)
        }
    }

    @MainActor var title: String { Loc.lookup(nameKey) ?? nameKey }

    var staleAfter: Double { max(staleAfterMs, (Mode22.tierMs[tier] ?? 0) * 3) }
}

@MainActor func groupTitle(_ group: String) -> String {
    switch group {
    case "oil": s("Oil", "Yağ")
    case "boost": s("Boost", "Turbo")
    case "fuel": s("Fuel", "Yakıt")
    case "ignition": s("Ignition", "Ateşleme")
    case "valvetrain": s("Valvetrain", "Supap Sistemi")
    case "temps": s("Temperatures", "Sıcaklıklar")
    case "electrical": s("Electrical", "Elektrik")
    case "drivetrain": s("Drivetrain", "Aktarma")
    case "experimental": s("Experimental", "Deneysel")
    default: s("Other", "Diğer")
    }
}

@MainActor func mode22StateText(_ state: Mode22ResultState) -> String {
    switch state {
    case .waiting: s("Waiting", "Bekleniyor")
    case .ok: s("OK", "Tamam")
    case .negative: s("Refused", "Reddedildi")
    case .noData: s("No data", "Veri yok")
    case .error: s("Error", "Hata")
    }
}

/// One value drawn according to its spec. A stale value is greyed and labelled.
struct MetricCard: View {
    let title: String
    let spec: MetricSpec
    let value: Double?
    let samples: [MetricSample]
    var note: String?
    var stale = false
    let selected: Bool
    let select: () -> Void

    var body: some View {
        SelectableCard(isSelected: selected, action: select) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.micro).foregroundStyle(Theme.textSecondary).lineLimit(2)
                graphic.frame(maxWidth: .infinity, minHeight: 90)
                    .saturation(stale ? 0 : 1).opacity(stale ? 0.5 : 1)
                if let note { Badge(note, tone: .warn) }
                else if stale { Badge(s("Stale", "Güncel değil"), tone: .warn) }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var number: String { value.map { spec.text($0) + (spec.unit.isEmpty ? "" : " " + spec.unit) } ?? "-" }
    private var numberText: some View { Text(number).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit() }

    @ViewBuilder private var graphic: some View {
        if let value {
            switch spec.kind {
            case .radial:
                RingGauge(fraction: spec.fraction(value), value: spec.text(value), caption: spec.unit, size: 100)
            case .bar:
                VStack(spacing: 6) {
                    numberText
                    ProgressView(value: spec.fraction(value)).tint(Theme.accent)
                }
            case .level:
                HStack(spacing: 12) {
                    GeometryReader { g in
                        ZStack(alignment: .bottom) {
                            Theme.border
                            Theme.accent.frame(height: g.size.height * spec.fraction(value))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .frame(width: 26, height: 80)
                    numberText
                }
            case .centered:
                VStack(spacing: 6) {
                    numberText
                    GeometryReader { g in
                        let offset = (spec.fraction(value) - 0.5) * g.size.width
                        ZStack {
                            Capsule().fill(Theme.border)
                            Rectangle().fill(Theme.accent).frame(width: abs(offset)).offset(x: offset / 2)
                            Rectangle().fill(Theme.textTertiary).frame(width: 1)
                        }
                    }
                    .frame(height: 8)
                }
            case .trend:
                VStack(spacing: 4) {
                    numberText
                    HistoryChart(samples: samples, label: title).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 44)
                }
            case .state:
                let raw = Int(value)
                Badge(spec.text(value) + String(format: " (0x%02X)", raw), tone: raw == 0 ? .neutral : .accent)
            }
        } else {
            Text("-").font(.title3).foregroundStyle(.secondary)
        }
    }
}

struct HistoryChart: View {
    let samples: [MetricSample]
    let label: String

    var body: some View {
        let points = MetricHistory.downsample(samples, maxPoints: 300)
        let bounds = MetricHistory.axisBounds(points.map(\.value).min() ?? 0, points.map(\.value).max() ?? 0)
        Chart(points, id: \.t) {
            let x = PlottableValue.value("t", Date(timeIntervalSince1970: $0.t / 1000))
            AreaMark(x: x, yStart: .value("min", bounds.0), yEnd: .value(label, $0.value))
                .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
            LineMark(x: x, y: .value(label, $0.value)).lineStyle(StrokeStyle(lineWidth: 2))
        }
        .foregroundStyle(Theme.accent)
        .chartYScale(domain: bounds.0...bounds.1)
        .chartYAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(Theme.border); AxisValueLabel().font(.micro) } }
        .chartXAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(Theme.border); AxisValueLabel().font(.micro) } }
    }
}
