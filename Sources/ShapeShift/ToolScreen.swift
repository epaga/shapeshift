import AppKit
import SwiftUI
import ShapeShiftKit

struct ToolScreen: View {
    @Environment(ToolStore.self) private var store
    let tool: ToolEntry

    var body: some View {
        // Reading the generation makes this refresh when a new build goes live.
        let generation = tool.generation
        VStack(spacing: 0) {
            ProblemBanner(tool: tool)
            if tool.view != nil {
                ToolHost(view: tool.view, generation: generation)
            } else {
                Spacer()
                if tool.phase == .compiling { ProgressView("Building…").controlSize(.small) }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { ShapeBar(tool: tool) }
        .navigationTitle(tool.info.name)
        .navigationSubtitle(tool.info.summary)
        .toolbar {
            ToolbarItemGroup {
                Button("Edit Source", systemImage: "curlybraces") { NSWorkspace.shared.open(tool.url) }
                    .help("Open the source. Saving it reloads the tool.")
                Menu("More", systemImage: "ellipsis") { ToolMenu(tool: tool) }
            }
        }
    }
}

/// Puts a tool's own long-lived view on screen.
private struct ToolHost: NSViewRepresentable {
    let view: NSView?
    let generation: Int

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        guard let view, container.subviews.first !== view else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
    }
}

private struct ProblemBanner: View {
    @Environment(ToolStore.self) private var store
    @Environment(Forge.self) private var forge
    let tool: ToolEntry

    var body: some View {
        switch tool.phase {
        case .ready, .compiling: EmptyView()
        case .failed(let message):
            banner(title: "This version does not compile",
                   note: tool.view == nil ? "" : "The last working version is still running.", detail: message) {
                fixButton("Fix the compile errors.")
            }
        case .crashed(let trace):
            banner(title: "\(tool.info.name) crashed, so it was switched off", note: "", detail: trace) {
                Button("Try Again") { store.rebuild(tool) }
                fixButton("Find and fix the crash.")
            }
        }
    }

    private func fixButton(_ prompt: String) -> some View {
        Button("Fix with AI", systemImage: "sparkles") { forge.start(prompt, target: .tool(tool.id)) }
            .buttonStyle(.borderedProminent)
            .disabled(forge.job(for: tool.id)?.stage.isRunning == true)
    }

    private func banner(title: String, note: String, detail: String, @ViewBuilder actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
                Text(note).foregroundStyle(.secondary)
                Spacer()
                actions()
            }
            ScrollView {
                Text(detail).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 130)
        }
        .padding(14)
        .background(.orange.opacity(0.1), in: .rect(cornerRadius: 14))
        .padding(16)
    }
}

/// Always under the tool: say what should be different, and it changes while you use it.
private struct ShapeBar: View {
    @Environment(Forge.self) private var forge
    @Environment(FocusRequests.self) private var focus
    let tool: ToolEntry
    @State private var prompt = ""
    @State private var focused = false
    @State private var attachments = Attachments()

    var body: some View {
        let job = forge.job(for: tool.id)
        let running = job?.stage.isRunning == true
        VStack(spacing: 0) {
            if let job {
                JobStatus(job: job).padding(.horizontal, 16).padding(.top, 12)
            }
            if !attachments.items.isEmpty || attachments.loading > 0 || attachments.problem != nil {
                VStack(alignment: .leading, spacing: 6) { AttachmentStrip(attachments: attachments) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(.tint)
                PromptField(placeholder: "Change anything about \(tool.info.name)…", text: $prompt,
                            focused: $focused, attachments: attachments, lines: 1...5, onSubmit: send)
                if prompt.isEmpty, !focused { Text("⌘E").font(.caption).foregroundStyle(.tertiary) }
                AttachButton(attachments: attachments)
                EnginePicker()
                SendButton(enabled: !prompt.isEmpty && !running && attachments.loading == 0, action: send)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .dropDestination(for: URL.self) { urls, _ in attachments.add(urls); return true }
        .tint(tool.info.tint.color)
        .frame(maxWidth: 680)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .animation(.snappy(duration: 0.2), value: job?.id)
        .onChange(of: focus.shape) { focused = true }
    }

    private func send() {
        guard attachments.loading == 0 else { return }
        if forge.start(prompt, attachments: attachments.items, target: .tool(tool.id)) != nil {
            prompt = ""
            attachments.clear()
        }
    }
}
