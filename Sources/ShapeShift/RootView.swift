import SwiftUI
import ShapeShiftKit

struct RootView: View {
    @Environment(ToolStore.self) private var store

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 340)
        } detail: {
            if let tool = store.current {
                ToolScreen(tool: tool).id(tool.id)
            } else {
                ForgeScreen()
            }
        }
        .frame(minWidth: 760, minHeight: 480)
    }
}

struct Sidebar: View {
    @Environment(ToolStore.self) private var store
    @Environment(Forge.self) private var forge
    @Environment(FocusRequests.self) private var focus
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var searching: Bool

    var body: some View {
        @Bindable var store = store
        let results = store.matches(query)

        List(selection: Binding { store.route } set: { if let route = $0 { store.route = route } }) {
            if query.isEmpty {
                Label {
                    Text("Forge")
                } icon: {
                    ToolIcon("sparkles", tint: .purple, size: 22)
                }
                .tag(Route.forge)
            }
            Section(query.isEmpty ? "Tools" : "Results") {
                ForEach(results) { tool in
                    ToolRow(tool: tool, working: forge.job(for: tool.id)?.stage.isRunning == true)
                        .tag(Route.tool(tool.id))
                        .listRowBackground(
                            searching && !query.isEmpty && results.firstIndex { $0 === tool } == highlighted
                            ? RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.22)).padding(.horizontal, 10) : nil)
                        .contextMenu { ToolMenu(tool: tool) }
                }
                if !query.isEmpty, results.isEmpty {
                    Button { submit(results) } label: {
                        Label("Forge “\(query)”", systemImage: "sparkles").lineLimit(2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find or make a tool", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .onSubmit { submit(results) }
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(results.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                    .onExitCommand { query = ""; searching = false }
                if query.isEmpty { Text("⌘K").font(.caption).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.fill.tertiary, in: .capsule)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onChange(of: query) { highlighted = 0 }
        .onChange(of: focus.search) { searching = true }
    }

    /// Return opens the highlighted tool. When nothing matches, it builds what you typed.
    private func submit(_ results: [ToolEntry]) {
        guard !query.isEmpty else { return }
        if results.indices.contains(highlighted) {
            store.route = .tool(results[highlighted].id)
        } else {
            store.route = .forge
            forge.start(query, target: .newTool)
        }
        query = ""
        searching = false
    }
}

struct ToolRow: View {
    let tool: ToolEntry
    let working: Bool

    var body: some View {
        Label {
            HStack {
                Text(tool.info.name).lineLimit(1)
                Spacer(minLength: 4)
                if working || tool.phase == .compiling {
                    ProgressView().controlSize(.mini)
                } else if tool.phase != .ready {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Needs attention")
                }
            }
        } icon: {
            ToolIcon(tool.info.icon, tint: tool.info.tint, size: 22)
        }
    }
}

struct ToolMenu: View {
    @Environment(ToolStore.self) private var store
    let tool: ToolEntry

    var body: some View {
        Button("Edit Source", systemImage: "curlybraces") { NSWorkspace.shared.open(tool.url) }
        Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([tool.url]) }
        Button("Rebuild", systemImage: "arrow.clockwise") { store.rebuild(tool) }
        Menu("Earlier Versions", systemImage: "clock.arrow.circlepath") {
            ForEach(History.versions(of: tool.id).prefix(20)) { version in
                Button(version.date.formatted(date: .abbreviated, time: .standard)) {
                    if let source = try? String(contentsOf: version.url, encoding: .utf8) {
                        try? store.install(source, as: tool.id)
                    }
                }
            }
        }
        Divider()
        Button("Move to Trash", systemImage: "trash", role: .destructive) { store.trash(tool) }
    }
}
