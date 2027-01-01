#if DEBUG
import AppKit
import BMWCore
import DiagCore
import ECUSimCore
import Foundation

struct SmokeStep: Codable { let name: String; let ok: Bool; let detail: String; let ms: Int; let screenshot: String? }
struct SmokeReport: Codable { let lang: String; let dark: Bool; let steps: [SmokeStep] }

enum WindowSnapshot {
    /// screencapture of this window (permission comes from the launching terminal); cacheDisplay only if that fails.
    @MainActor static func capture(_ window: NSWindow, to url: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
        if (try? p.run()) != nil {
            p.waitUntilExit()
            if p.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) { return true }
        }
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        return (try? rep.representation(using: .png, properties: [:])?.write(to: url)) != nil
    }
}

/// DEBUG-only: drives every screen and key action on the in-process twin, then writes report.json + PNGs and quits.
@MainActor final class UISmokeRunner {
    private let model: AppModel
    private let dir: URL
    private var steps: [SmokeStep] = []
    private var detail = ""
    private var shot: String?
    private var preBackup: URL?

    init(model: AppModel) {
        self.model = model
        let args = UserDefaults.standard
        dir = URL(fileURLWithPath: args.string(forKey: "smokeOut") ?? NSHomeDirectory() + "/Library/Application Support/BMWWorkshop/smoke/\(Int(Date().timeIntervalSince1970))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    static func startIfRequested(_ model: AppModel) async {
        guard UserDefaults.standard.bool(forKey: "uiSmoke") else { return }
        let report = await UISmokeRunner(model: model).run()
        _ = report
        NSApp.terminate(nil)
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func waitIdle(_ timeout: TimeInterval = 20) async -> Bool {
        await pause(0.4)
        let end = Date().addingTimeInterval(timeout)
        while (model.busy || model.state == .connecting) && Date() < end { await pause(0.2) }
        return !model.busy
    }

    private func snap(_ name: String) -> String? {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return nil }
        let file = String(format: "%02d-", steps.count) + name.replacingOccurrences(of: "/", with: "_") + ".png"
        return WindowSnapshot.capture(window, to: dir.appending(path: file)) ? file : nil
    }

    func visit(_ screen: Screen, tab: Int? = nil) async {
        model.requestedFeatureTab = tab
        model.requestedScreen = screen
        await pause(tab == nil ? 1.2 : 2.5)
        shot = snap(screen.rawValue + (tab.map { "-\($0)" } ?? ""))
    }

    func step(_ name: String, _ body: () async throws -> Bool) async {
        detail = ""
        shot = nil
        let start = Date()
        var ok = false
        do { ok = try await body() } catch { detail += " \(error)" }
        if let e = model.errorText { ok = false; detail += " error: " + e; model.errorText = nil }
        steps.append(SmokeStep(name: name, ok: ok, detail: detail.trimmingCharacters(in: .whitespaces), ms: Int(Date().timeIntervalSince(start) * 1000), screenshot: shot))
    }

    func run() async -> SmokeReport {
        let ud = UserDefaults.standard
        let (lang, dark) = (ud.string(forKey: "smokeLang") ?? "en", ud.bool(forKey: "smokeDark"))
        await pause(2)
        model.settings.language = lang
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        await pause(1)
        await offlineAndConnect()
        await diagnostics()
        await ecuAndCoding()
        await backupsFAAndDME()
        await flashAndEnd()
        let report = SmokeReport(lang: lang, dark: dark, steps: steps)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(report).write(to: dir.appending(path: "report.json"))
        return report
    }

    private func connectTwin() async -> Bool {
        model.startTwin(UserDefaults.standard.string(forKey: "smokeTwin").map { URL(fileURLWithPath: $0) })
        var waited = 0
        while !model.isConnected && waited < 150 { await pause(0.2); waited += 1 }
        return model.isConnected
    }

    private func offlineAndConnect() async {
        for screen in Screen.allCases { await step("offline " + screen.rawValue) { await visit(screen); return true } }
        await step("twin connect") {
            let ok = await connectTwin()
            detail = "vin=\(model.vin)"
            return ok && model.vin == ECUSimulator.vin && model.capabilities == .enet
        }
    }

    private func diagnostics() async {
        await step("vehicle + health") { await visit(.vehicle); model.scanHealth(); let ok = await waitIdle(); await visit(.health); return ok }
        await step("dtc obd + modules") {
            model.readDTCs(); _ = await waitIdle()
            model.readModuleDTCs(nil); _ = await waitIdle()
            await visit(.dtc)
            let n = model.moduleDTCs.values.reduce(0) { $0 + $1.count }
            detail = "module dtcs=\(n)"
            return n >= 1
        }
        await step("freeze / readiness / battery") {
            model.readFreezeFrame(); _ = await waitIdle(); await visit(.freeze)
            model.readReadiness(); _ = await waitIdle(); await visit(.readiness)
            model.refreshVoltage(); _ = await waitIdle(); await visit(.battery)
            return true
        }
        await step("live data + relayed") {
            model.recording = true
            await visit(.live); await pause(3)
            model.readRelayedEngine(); _ = await waitIdle()
            model.recording = false
            detail = "rpm=\(model.relayed[0xDA34].map { "\($0)" } ?? "nil")"
            return model.relayed[0xDA34] != nil
        }
        await step("benchmark arm/cancel") {
            await visit(.benchmark); model.armBenchmark(); await pause(1); model.cancelBenchmark(); await pause(0.5)
            return model.benchmarkPhase == .idle
        }
    }

    private func ecuAndCoding() async {
        await step("ecu manager scan") {
            model.scanModules(); _ = await waitIdle(40); await visit(.bmwModules)
            detail = "modules=\(model.modules.count)"
            return model.modules.count >= 9
        }
        await step("identify + dump 0x40") {
            model.identify(0x40); _ = await waitIdle(); model.dumpCoding(0x40); _ = await waitIdle(40)
            return model.identities[0x40] != nil && !(model.dumps[0x40]?.blocks.isEmpty ?? true)
        }
        await step("pre-edit backup") {
            model.createBackup(); _ = await waitIdle(60); model.loadBackups(); preBackup = model.backups.first?.url
            return preBackup != nil
        }
        await step("param edit: plan + execute + read back") {
            guard let block = model.dumps[0x40]?.blocks else { detail = "no blocks"; return false }
            for f in model.catalogFields where f.ecu == 0x40 && f.editable {
                guard let b = block[f.did], let now = CodingCatalog.decode(f, block: b),
                      let other = f.values.first(where: { $0.code.uppercased() != now.code.uppercased() }),
                      let built = RecipeFactory.field(f, newCode: other.code), CodingDenyList.reason(built.entry) == nil else { continue }
                model.resetCoding()
                model.planCoding(built.recipe, built.entry, built.entry.values[built.index]); _ = await waitIdle(30)
                guard model.codingPlan != nil else { detail = "plan failed: \(model.codingMessage ?? "-")"; continue }
                model.executeCoding(built.recipe, confirmed: true); _ = await waitIdle(30)
                model.dumpCoding(0x40); _ = await waitIdle(40)
                let after = model.dumps[0x40]?.blocks[f.did].flatMap { CodingCatalog.decode(f, block: $0) }?.code
                detail = "\(f.name) -> \(other.code), read back \(after ?? "nil"); \(model.codingMessage ?? "")"
                return after?.uppercased() == other.code.uppercased()
            }
            return false
        }
        await step("raw edit: flip bit, plan + execute + read back") {
            guard let cafd = model.cafd(0x40) else { detail = "no CAFD"; return false }
            detail = "blocks=\(model.dumps[0x40]?.blocks.count ?? 0) cafd=\(cafd)"
            for (did, old) in (model.dumps[0x40]?.blocks ?? [:]).sorted(by: { $0.key < $1.key }) where !old.isEmpty {
                var new = old
                new[old.count - 1] ^= 0x01
                guard let built = RecipeFactory.raw(module: 0x40, did: did, old: old, new: new, cafd: cafd, names: model.catalogNames(0x40, did)),
                      CodingDenyList.reason(built.entry) == nil else { continue }
                model.resetCoding()
                model.planCoding(built.recipe, built.entry, built.entry.values[built.index]); _ = await waitIdle(30)
                guard model.codingPlan != nil else { detail = String(format: "DID %04X plan failed: ", did) + (model.codingMessage ?? model.errorText ?? "-"); continue }
                model.executeCoding(built.recipe, confirmed: true); _ = await waitIdle(30)
                model.dumpCoding(0x40); _ = await waitIdle(40)
                detail = String(format: "DID %04X ", did) + (model.codingMessage ?? "")
                return model.dumps[0x40]?.blocks[did] == new
            }
            return false
        }
        for tab in 0..<4 { await step("hidden features tab \(tab)") { await visit(.bmwFeatures, tab: tab); return true } }
        await step("recipes: import, read, delete") {
            guard let data = sampleRecipeData() else { detail = "no sample"; return false }
            model.importRecipe(data, fileName: "smoke-sample.json"); model.loadRecipes()
            guard let r = model.recipes.first(where: { $0.file == "smoke-sample.json" }) else { return false }
            model.readFeatures(r.recipe); _ = await waitIdle(30); await visit(.recipes)
            model.deleteRecipe("smoke-sample.json")
            return !model.recipes.contains { $0.file == "smoke-sample.json" }
        }
    }

    private func backupsFAAndDME() async {
        await step("backup verify + compare + restore plan") {
            await visit(.backups)
            model.createBackup(); _ = await waitIdle(60); model.loadBackups()
            guard let latest = model.backups.first?.url else { return false }
            model.verifyBackup(latest)
            guard model.backups.first?.ok == true, let pre = preBackup else { detail = "sha not ok"; return false }
            model.compareBackup(pre, with: nil); _ = await waitIdle(60)
            let n = model.backupDiff?.count ?? 0
            model.resetCoding()
            var planned = false
            if let r = model.moduleRestoreRecipe(pre, ecu: 0x40) { model.planRestore(r, pre); _ = await waitIdle(30); planned = model.codingPlan != nil }
            model.resetCoding()
            model.deleteBackup(latest); model.deleteBackup(pre)
            detail = "diffs=\(n) restorePlan=\(planned)"
            return n >= 1 && planned
        }
        await step("FA read, edit, save, compare") {
            await visit(.vehicleOrder)
            guard var fa = model.vehicleOrderParsed else { detail = "no FA"; return false }
            let sas = Set(fa.saCodes)
            let original = fa
            _ = fa.add(sa: "9ZZ"); _ = fa.remove(sa: "205")
            model.saveFA(fa, name: "smoke-fa.txt")
            let d = original.diff(fa)
            detail = "series=\(fa.series) sa=\(sas.count) added=\(d.added) removed=\(d.removed)"
            return original.series == "F020" && ["205", "494", "609"].allSatisfy(sas.contains) && !model.store.faFiles(model.vin).isEmpty && d.added == ["9ZZ"]
        }
        await step("DME identity") {
            model.readDMEIdentity(); _ = await waitIdle(); await visit(.dme)
            return !(model.identities[0x12]?.svk.isEmpty ?? true)
        }
    }

    private func flashAndEnd() async {
        await step("flash read") {
            model.readFlash(0x12); _ = await waitIdle(60)
            detail = model.flashMessage ?? ""
            return model.lastFlashRead != nil && !model.flashFailed
        }
        await step("calibration demo + flash plan + execute") {
            await visit(.calibration)
            guard let url = Bundle.main.url(forResource: "sim-dme-demo.mapdef", withExtension: "json"), let data = try? Data(contentsOf: url),
                  let file = try? MapDefinitionFile.load(data), let raw = model.lastFlashRead.flatMap({ try? Data(contentsOf: $0) }) else { detail = "no demo"; return false }
            var image = BinaryImage(data: raw, name: "demo.bin")
            guard let map = file.maps.first(where: { !$0.isReadOnly }) else { return false }
            let v = map.cells(in: image)[0][0]
            do { try map.set(row: 0, col: 0, physical: v + 1, in: &image) } catch { try map.set(row: 0, col: 0, physical: v - 1, in: &image) }
            for p in (file.checksums ?? []).compactMap(ChecksumDefinition.provider) { try p.fix(&image) }
            let before = model.identities[0x12]?.programmingCounter
            model.planFlash(0x12, image: image.bytes); _ = await waitIdle(60)
            guard model.flashPlan != nil else { detail = model.flashMessage ?? "no plan"; return false }
            model.executeFlash(confirmed: true); _ = await waitIdle(90)
            model.readDMEIdentity(); _ = await waitIdle()
            let after = model.identities[0x12]?.programmingCounter
            detail = "\(model.flashMessage ?? "") counter \(before.map(String.init) ?? "nil") -> \(after.map(String.init) ?? "nil")"
            return !model.flashFailed && model.flashPlan == nil && (before ?? -1) + 1 == after
        }
        await step("reject: flash on non-simulator (mock)") {
            // The mock link occasionally drops during its first poll; retry the connect rather than test a dead link.
            var attempts = 0
            repeat {
                attempts += 1
                model.connect(.mock); await pause(1)
                var waited = 0
                while (model.state == .connecting || model.capabilities != .elmPro) && waited < 150 { await pause(0.2); waited += 1 }
                _ = await waitIdle(); await pause(1)
            } while model.state != .connected && attempts < 3
            model.planFlash(0x12, image: [0]); _ = await waitIdle()
            detail = (model.flashMessage ?? "") + " attempts=\(attempts) state=\(model.state)"
            return model.flashFailed && model.flashPlan == nil
        }
        await step("log export + disconnect") {
            await visit(.log)
            let rows = LogExport.csv(model.log).split(separator: "\n").count
            await model.disconnect()
            detail = "log rows=\(rows)"
            return rows > 1 && model.state == .disconnected
        }
    }
}
#endif
