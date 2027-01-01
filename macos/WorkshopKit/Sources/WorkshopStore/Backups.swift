import CryptoKit
import Foundation

/// Backups and recipes. Backup files are read-only and carry a `.sha256` sidecar.
public extension WorkshopStore {
    private func backupDirectory(_ vin: String) -> URL {
        let safe = vin.filter { $0.isLetter || $0.isNumber }
        return root.appending(path: "vehicles/\(safe.isEmpty ? "unknown" : safe)/backups")
    }

    fileprivate func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    @discardableResult
    func saveBackup(_ data: Data, vin: String) throws -> URL {
        let directory = backupDirectory(vin)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json")
        let sidecar = url.appendingPathExtension("sha256")
        try data.write(to: url, options: .withoutOverwriting)
        try Data("\(digest(data))  \(url.lastPathComponent)\n".utf8).write(to: sidecar, options: .withoutOverwriting)
        for file in [url, sidecar] { try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path) }
        guard verifyBackup(url) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Newest first.
    func backups(_ vin: String) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: backupDirectory(vin), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func verifyBackup(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let sidecar = try? String(contentsOf: url.appendingPathExtension("sha256"), encoding: .utf8)
        else { return false }
        return sidecar.split(separator: " ").first.map(String.init) == digest(data)
    }

    /// Recipe entries that were written and read back on the simulator, by content hash.
    private var verifiedFile: URL { root.appending(path: "recipes/verified.txt") }

    func isSimulatorVerified(_ entry: some Encodable) -> Bool {
        guard let hash = hash(entry), let text = try? String(contentsOf: verifiedFile, encoding: .utf8) else { return false }
        return text.split(separator: "\n").contains(Substring(hash))
    }

    func markSimulatorVerified(_ entry: some Encodable) {
        guard let hash = hash(entry), !isSimulatorVerified(entry) else { return }
        let text = (try? String(contentsOf: verifiedFile, encoding: .utf8)) ?? ""
        try? Data((text + hash + "\n").utf8).write(to: verifiedFile, options: .atomic)
    }

    private func hash(_ entry: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(entry)).map(digest)
    }

    /// Callers validate the data first.
    func saveRecipe(_ data: Data, fileName: String) throws {
        try data.write(to: root.appending(path: "recipes/\(fileName)"), options: .atomic)
    }

    func recipes() -> [(file: String, data: Data)] {
        let directory = root.appending(path: "recipes")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.sorted().compactMap { name in
            (try? Data(contentsOf: directory.appending(path: name))).map { (name, $0) }
        }
    }
}

/// Recipe/backup management, FA files and flash images.
public extension WorkshopStore {
    private func vehicleDirectory(_ vin: String, _ folder: String) -> URL {
        let safe = vin.filter { $0.isLetter || $0.isNumber }
        return root.appending(path: "vehicles/\(safe.isEmpty ? "unknown" : safe)/\(folder)")
    }

    func deleteRecipe(_ file: String) throws {
        try FileManager.default.removeItem(at: root.appending(path: "recipes/\((file as NSString).lastPathComponent)"))
    }

    /// Removes the file and its `.sha256` sidecar (both are read-only).
    func deleteBackup(_ url: URL) throws {
        for f in [url, url.appendingPathExtension("sha256")] where FileManager.default.fileExists(atPath: f.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.path)
            try FileManager.default.removeItem(at: f)
        }
    }

    /// The bytes, only when the SHA256 sidecar matches.
    func loadBackup(_ url: URL) -> Data? { verifyBackup(url) ? try? Data(contentsOf: url) : nil }

    /// Read-only file with a SHA256 sidecar inside `folder` of the vehicle.
    private func saveHashed(_ data: Data, vin: String, folder: String, name: String) throws -> URL {
        let directory = vehicleDirectory(vin, folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))-\((name as NSString).lastPathComponent)")
        try data.write(to: url, options: .withoutOverwriting)
        try Data("\(digest(data))  \(url.lastPathComponent)\n".utf8).write(to: url.appendingPathExtension("sha256"), options: .withoutOverwriting)
        return url
    }

    func saveFA(_ data: Data, vin: String, name: String) throws -> URL { try saveHashed(data, vin: vin, folder: "fa", name: name) }
    func saveFlashImage(_ data: Data, vin: String, name: String) throws -> URL { try saveHashed(data, vin: vin, folder: "flash", name: name) }

    func faFiles(_ vin: String) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: vehicleDirectory(vin, "fa"), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension != "sha256" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
