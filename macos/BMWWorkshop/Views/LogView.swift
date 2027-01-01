import DiagTransport
import SwiftUI
import UniformTypeIdentifiers

enum LogExport {
    static func csv(_ entries: [SessionEntry]) -> String {
        func q(_ x: String) -> String { "\"" + x.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return (["time,request,response,error"] + entries.map {
            [ISO8601DateFormatter().string(from: $0.timestamp), q($0.request), q($0.response ?? ""), q($0.error ?? "")].joined(separator: ",")
        }).joined(separator: "\n")
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var onlyErrors = false

    private var entries: [(offset: Int, element: SessionEntry)] {
        let q = query.lowercased()
        return Array(model.log.enumerated()).filter { _, e in
            if onlyErrors && e.error == nil { return false }
            if q.isEmpty { return true }
            return e.request.lowercased().contains(q) || (e.response ?? e.error ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            PageHeader(s("Session Log", "Oturum Logu"), subtitle: model.store.root.path, icon: "text.alignleft") {
                HStack {
                    Badge("\(model.log.count)")
                    Button(s("Export", "Dışa aktar")) { export() }.disabled(model.log.isEmpty).appButton()
                }
            }
            if model.log.isEmpty {
                EmptyState(icon: "text.alignleft", title: s("Log is empty", "Log boş"),
                           message: s("Adapter traffic appears here after you connect.", "Bağlandıktan sonra adaptör trafiği burada görünür."))
                ConnectHint()
                Spacer()
            } else {
                FilterBar(onClear: nil) {
                    SearchField("TX / RX", text: $query).frame(maxWidth: 320)
                    ToggleChip(s("Errors only", "Yalnız hatalar"), isOn: $onlyErrors)
                }
                table
            }
        }
        .padding(Theme.Space.xxl)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "session-log.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? LogExport.csv(model.log).write(to: url, atomically: true, encoding: .utf8)
    }

    private var table: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(entries, id: \.offset) { item in line(item.offset, item.element) }
                } header: {
                    HStack(spacing: 8) {
                        Text(s("Time", "Saat")).frame(width: 80, alignment: .leading)
                        Text(s("Request", "İstek")).frame(width: 220, alignment: .leading)
                        Text(s("Response", "Yanıt")).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.micro).foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.surfaceRaised)
                }
            }
        }
        .defaultScrollAnchor(.bottom)
        .surface()
    }

    private func line(_ i: Int, _ e: SessionEntry) -> some View {
        let bad = e.error != nil
        return HStack(spacing: 8) {
            Text(e.timestamp.formatted(date: .omitted, time: .standard)).frame(width: 80, alignment: .leading)
            Text(e.request).frame(width: 220, alignment: .leading)
            Text((e.response ?? e.error ?? "").replacingOccurrences(of: "\r", with: " ")).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.mono).textSelection(.enabled)
        .foregroundStyle(bad ? Theme.bad : Color.primary)
        .padding(.horizontal, 12).padding(.vertical, 3)
        .background(bad ? Tone.bad.soft : i % 2 == 1 ? Theme.surfaceSunken.opacity(0.4) : .clear)
    }
}
