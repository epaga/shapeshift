import SwiftUI
import ShapeShiftKit

struct Ports: Tool {
    static let info = ToolInfo(
        name: "Ports", icon: "network", tint: .teal,
        summary: "See what is listening, and stop it", keywords: ["kill", "localhost", "server", "process", "lsof"])

    struct Listener: Identifiable, Equatable {
        let port: Int, pid: Int32, process: String, address: String
        var id: String { "\(pid)-\(port)-\(address)" }
    }

    @AppStorage("filter") private var filter = ""
    @State private var listeners: [Listener] = []
    @State private var selection: Listener.ID?
    @State private var loading = true
    @State private var problem: String?
    @State private var stopping: Listener?

    private var shown: [Listener] {
        filter.isEmpty ? listeners : listeners.filter {
            "\($0.port)".hasPrefix(filter) || $0.process.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                TextField("Filter by port or process", text: $filter).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                if let problem { Text(problem).foregroundStyle(.orange).lineLimit(1) }
                Spacer()
                Button("Open in Browser", systemImage: "safari") {
                    if let port = selected?.port, let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
                }
                .disabled(selected == nil)
                Button("Stop", systemImage: "stop.fill") { stopping = selected }.disabled(selected == nil)
            }
            Table(shown, selection: $selection) {
                TableColumn("Port") { Text(String($0.port)).monospacedDigit().fontWeight(.medium) }.width(min: 60, ideal: 80, max: 100)
                TableColumn("Process") { Text($0.process) }
                TableColumn("Address") { Text($0.address).foregroundStyle(.secondary) }
                TableColumn("PID") { Text(String($0.pid)).monospacedDigit().foregroundStyle(.secondary) }.width(min: 60, ideal: 80, max: 100)
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                if shown.isEmpty, !loading {
                    ContentUnavailableView(filter.isEmpty ? "Nothing is listening" : "No matches", systemImage: "network.slash")
                }
            }
        }
        .padding(20)
        .task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .confirmationDialog("Stop \(stopping?.process ?? "process")?", isPresented: Binding { stopping != nil } set: { if !$0 { stopping = nil } },
                            presenting: stopping) { listener in
            Button("Stop Process \(String(listener.pid))", role: .destructive) { stop(listener) }
        } message: { Text("It is listening on port \(String($0.port)). Unsaved work in it may be lost.") }
    }

    private var selected: Listener? { shown.first { $0.id == selection } }

    private func stop(_ listener: Listener) {
        Task {
            let result = await Shell.exec("/bin/kill", [String(listener.pid)])
            problem = result.ok ? nil : result.text
            try? await Task.sleep(for: .milliseconds(250))
            await refresh()
        }
    }

    private func refresh() async {
        let result = await Shell.exec("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"])
        var pid: Int32 = 0, process = "", found: [Listener] = [], seen = Set<String>()
        for line in result.stdout.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = Int32(value) ?? 0
            case "c": process = value.replacingOccurrences(of: "\\x20", with: " ")
            case "n":
                guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let listener = Listener(port: port, pid: pid, process: process, address: String(value[..<colon]))
                if seen.insert(listener.id).inserted { found.append(listener) }
            default: continue
            }
        }
        found.sort { ($0.port, $0.pid, $0.address) < ($1.port, $1.pid, $1.address) }
        if found != listeners { listeners = found }
        loading = false
    }
}
