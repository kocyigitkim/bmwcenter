import BMWCore
import SwiftUI

/// Read-only before/after comparison of a module's coding blocks. Nothing is written.
struct HFVerifyView: View {
    @Environment(AppModel.self) private var model
    let fields: [HFField]
    @State private var module = ""
    @State private var before: CodingDump?
    @State private var after: CodingDump?
    @State private var waiting: Bool?   // true = reading "before", false = reading "after"

    private struct Diff: Identifiable {
        let did: UInt16, offset: Int, old: UInt8, new: UInt8
        var id: String { "\(did)/\(offset)" }
        var bits: UInt8 { old ^ new }
    }

    private var modules: [(ecu: String, module: String)] {
        Set(fields.map { "\($0.ecu)|\($0.module)" }).sorted().map { let p = $0.split(separator: "|").map(String.init); return (p[0], p[1]) }
    }
    private var ecuByte: UInt8? { UInt8(module.dropFirst(2), radix: 16) }

    private var diffs: [Diff] {
        guard let before, let after else { return [] }
        var out: [Diff] = []
        for did in BMWDID.dumpBlocks {
            guard let b = before.blocks[did], let a = after.blocks[did] else { continue }
            for i in 0..<min(a.count, b.count) where a[i] != b[i] { out.append(Diff(did: did, offset: i, old: b[i], new: a[i])) }
        }
        return Array(out.prefix(300))
    }

    private func candidates(_ d: Diff) -> [HFField] {
        fields.filter { f in
            guard f.module == module, UInt16(f.group, radix: 16) == d.did, f.start_byte <= d.offset, d.offset <= f.end_byte else { return false }
            if f.start_byte == f.end_byte, let m = UInt8(f.mask.replacingOccurrences(of: "b", with: ""), radix: 2) { return m & d.bits != 0 }
            return true
        }
    }

    private func bin(_ b: UInt8) -> String { let s = String(b, radix: 2); return String(repeating: "0", count: 8 - s.count) + s }

    private var step: Int { before == nil ? 1 : after == nil ? 2 : 4 }

    var body: some View {
        Page {
            SafetyBanner()
            Gate(level: \.hiddenFeatureRead)
            Callout(s("Read only. Use this to find which feature bit a setting on this car maps to, e.g. to learn whether mirror folding or the digital speedometer exists here.",
                      "Salt okunur. Bu araçtaki bir ayarın hangi özellik bitine karşılık geldiğini bulmak içindir; örn. ayna katlama veya dijital hız göstergesi burada var mı."),
                    tone: .accent)
            moduleCard
            if before != nil, after != nil { result }
        }
        .onChange(of: model.dumps[ecuByte ?? 0]) {
            guard let w = waiting, let e = ecuByte, let d = model.dumps[e] else { return }
            if w { before = d; after = nil } else { after = d }
            waiting = nil
        }
    }

    private var moduleCard: some View {
        Card(title: s("Module", "Modül")) {
            Picker("", selection: $module) {
                Text("-").tag("")
                ForEach(modules, id: \.module) { Text("\($0.ecu) (\($0.module))").tag($0.module) }
            }.labelsHidden().onChange(of: module) { before = nil; after = nil; waiting = nil }
            StepIndicator([s("Read before", "Önceyi oku"), s("Change on car", "Araçta değiştir"), s("Read after", "Sonrayı oku")], current: step)
            HStack {
                Button(s("Read before", "Önceyi oku")) { read(true) }.appButton(before == nil ? .primary : .secondary)
                Button(s("Read after", "Sonrayı oku")) { read(false) }.disabled(before == nil).appButton(before != nil ? .primary : .secondary)
                if model.busy { ProgressView().controlSize(.small) }
            }
            .disabled(ecuByte == nil || !allowed(model, \.hiddenFeatureRead))
            if before != nil {
                Callout(s("Change one setting on the car (e.g. in iDrive) or write a change, then read again.",
                          "Araçta bir ayarı değiştirin (örn. iDrive'da) veya bir değişiklik yazın, sonra yeniden okuyun."), tone: .accent)
            }
        }
    }

    @ViewBuilder private var result: some View {
        let list = diffs
        SectionHeader(s("Changed bytes", "Değişen baytlar"), count: list.count)
        if list.isEmpty {
            EmptyState(icon: "equal.circle", title: s("No change found.", "Değişiklik bulunamadı."),
                       message: s("Both reads are identical.", "İki okuma aynı."))
        } else {
            RowGroup {
                ForEach(list) { d in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(format: "DID %04X · byte %d", d.did, d.offset)).font(.mono)
                        ByteDiff(old: [d.old], new: [d.new], highlight: [0])
                        BitStrip(old: d.old, new: d.new)
                        ForEach(candidates(d)) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.title).font(.system(size: 13))
                                Text(f.name).font(.mono).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
        }
    }

    private func read(_ isBefore: Bool) {
        guard let e = ecuByte else { return }
        model.dumps[e] = nil
        waiting = isBefore
        model.dumpCoding(e)
    }
}

private struct BitStrip: View {
    let old: UInt8
    let new: UInt8

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<8, id: \.self) { i in
                let bit = 7 - i
                let changed = (old ^ new) >> bit & 1 == 1
                Text("\((new >> bit) & 1)").font(.mono).frame(width: 22, height: 20)
                    .foregroundStyle(changed ? Theme.accent : Theme.textSecondary)
                    .background(changed ? Tone.accent.soft : Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 4))
            }
        }
    }
}
