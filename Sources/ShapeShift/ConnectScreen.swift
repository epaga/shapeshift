import AppKit
import SwiftUI
import ShapeShiftKit

/// Which AIs are ready, and whether the command line apps are signed in.
@Observable
final class AIStatus {
    enum Account: Equatable {
        case missing, checking, signedIn(String), signedOut, installed
    }

    private(set) var available: [AIEngine] = AIEngine.available
    private(set) var accounts: [String: Account] = [:]

    func refresh() {
        available = AIEngine.available
        for command in ["claude", "codex", "gemini"] {
            guard let path = Shell.which(command) else { accounts[command] = .missing; continue }
            if accounts[command] == nil || accounts[command] == .missing { accounts[command] = .checking }
            Task { accounts[command] = await Self.check(command, at: path) }
        }
    }

    private static func check(_ command: String, at path: String) async -> Account {
        switch command {
        case "claude":
            let result = await Shell.exec(path, ["auth", "status"])
            let json = try? JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any]
            guard json?["loggedIn"] as? Bool == true else { return .signedOut }
            return .signedIn(json?["authMethod"] as? String == "claude.ai" ? "Signed in with your Claude plan" : "Signed in")
        case "codex":
            let result = await Shell.exec(path, ["login", "status"])
            return result.text.localizedCaseInsensitiveContains("logged in") && result.ok ? .signedIn(result.text) : .signedOut
        default:
            let folder = URL.homeDirectory.appending(path: ".gemini")
            let signedIn = ["oauth_creds.json", "google_accounts.json"].contains {
                FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
            }
            return signedIn ? .signedIn("Signed in") : .installed
        }
    }
}

/// Runs a short setup script in a Terminal window, where you can see what happens and sign in.
enum TerminalScript {
    static func run(_ name: String, _ script: String) {
        let url = Compiler.cache.appending(path: "\(name).command")
        let text = """
        #!/bin/zsh -l
        export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
        clear
        \(script)
        echo
        echo "All done. You can close this window and go back to ShapeShift."

        """
        do {
            try FileManager.default.createDirectory(at: Compiler.cache, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                    configuration: NSWorkspace.OpenConfiguration())
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static let claude = """
    if ! command -v claude >/dev/null; then
      echo "Installing Claude Code from claude.ai…"
      curl -fsSL https://claude.ai/install.sh | bash || exit 1
      export PATH="$HOME/.local/bin:$PATH"
    fi
    echo
    echo "Your browser opens to sign in with your Claude account."
    claude auth login --claudeai
    """

    static let codex = """
    if ! command -v codex >/dev/null; then
      echo "Installing Codex from github.com/openai/codex…"
      case "$(uname -m)" in arm64) target=aarch64-apple-darwin ;; *) target=x86_64-apple-darwin ;; esac
      tmp=$(mktemp -d)
      curl -fsSL "https://github.com/openai/codex/releases/latest/download/codex-$target.tar.gz" | tar -xz -C "$tmp" || exit 1
      mkdir -p "$HOME/.local/bin"
      mv "$(find "$tmp" -type f -name 'codex*' | head -n 1)" "$HOME/.local/bin/codex" && chmod +x "$HOME/.local/bin/codex" || exit 1
      export PATH="$HOME/.local/bin:$PATH"
    fi
    echo
    echo "Your browser opens. Choose “Sign in with ChatGPT”."
    codex login
    """

    static let gemini = """
    if ! command -v gemini >/dev/null; then
      if command -v brew >/dev/null; then
        echo "Installing Gemini CLI with Homebrew…"; brew install gemini-cli || exit 1
      elif command -v npm >/dev/null; then
        echo "Installing Gemini CLI with npm…"; npm install -g @google/gemini-cli || exit 1
      else
        echo "Gemini CLI needs Node.js (nodejs.org) or Homebrew (brew.sh), and neither is installed."
        echo "The easy alternative: in ShapeShift's settings, use a free Gemini API key from aistudio.google.com."
        exit 1
      fi
    fi
    echo
    echo "Gemini starts now. Choose “Login with Google” and finish in your browser."
    echo "When it says you are signed in, type /quit and press Return."
    echo
    gemini
    """
}

/// Settings: connect a subscription, an API key, a local model or a command.
struct ConnectScreen: View {
    @Environment(AIStatus.self) private var status
    @AppStorage(AIEngine.customCommandKey) private var customCommand = ""
    @AppStorage(AI.webAccessKey) private var webAccess = false

    var body: some View {
        Form {
            Section {
                Toggle("Let the AI browse the web", isOn: $webAccess)
            } footer: {
                Text("It can search and read web pages when it makes or changes a tool, and when a tool asks it something. Takes longer, and API providers may charge for searches. Local models and custom commands cannot browse. Tools themselves can always use the internet.")
            }

            Section {
                SubscriptionRow(name: "Claude", detail: "Uses your Claude Pro or Max plan. Adds Claude Sonnet, Opus and Haiku.",
                                icon: "sparkle", command: "claude", script: TerminalScript.claude)
                SubscriptionRow(name: "ChatGPT", detail: "Uses your ChatGPT Plus or Pro plan, through OpenAI’s Codex.",
                                icon: "bubble.left.and.text.bubble.right", command: "codex", script: TerminalScript.codex)
                SubscriptionRow(name: "Gemini", detail: "Uses your Google account, through Gemini CLI. Needs Node.js or Homebrew.",
                                icon: "diamond", command: "gemini", script: TerminalScript.gemini)
            } header: {
                Text("Use a subscription you already have")
            } footer: {
                Text("Setting up opens Terminal, installs the official app if needed, and signs you in with your browser. Subscriptions can also change ShapeShift itself.")
            }

            Section {
                KeyRow(engine: .anthropic, detail: "Claude, paid per use.")
                KeyRow(engine: .openai, detail: "GPT models, paid per use.")
                KeyRow(engine: .google, detail: "Gemini. Has a free tier.")
                KeyRow(engine: .openrouter, detail: "Hundreds of models with one key.")
            } header: {
                Text("Or use an API key")
            } footer: {
                Text("Keys are kept in a file on this Mac that only your user account can read, and are sent only to their own provider.")
            }

            Section {
                LocalRow()
            } header: {
                Text("Or run a model on this Mac")
            } footer: {
                Text("Free and private. Works with Ollama, LM Studio, or anything with an OpenAI-compatible server. Small models write weaker tools.")
            }

            Section {
                TextField("Command", text: $customCommand, prompt: Text("e.g. llm -m my-model"))
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { status.refresh() }
            } header: {
                Text("Or any command")
            } footer: {
                Text("Runs in zsh, gets the prompt on standard input, and prints the reply.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 620)
        .frame(minHeight: 560, idealHeight: 760)
        .onAppear { status.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in status.refresh() }
        .onChange(of: customCommand) { status.refresh() }
    }
}

private struct SubscriptionRow: View {
    @Environment(AIStatus.self) private var status
    let name: String
    let detail: String
    let icon: String
    let command: String
    let script: String

    var body: some View {
        let account = status.accounts[command] ?? .checking
        HStack(spacing: 12) {
            ToolIcon(icon, tint: .purple, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                state(account).font(.callout)
            }
            Spacer()
            switch account {
            case .checking: ProgressView().controlSize(.small)
            case .signedIn: Button("Sign In Again") { TerminalScript.run(command, script) }.buttonStyle(.borderless)
            case .missing: Button("Set Up") { TerminalScript.run(command, script) }.buttonStyle(.borderedProminent)
            case .signedOut, .installed: Button("Sign In") { TerminalScript.run(command, script) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func state(_ account: AIStatus.Account) -> some View {
        switch account {
        case .signedIn(let note): Label(note, systemImage: "checkmark.circle.fill").foregroundStyle(.green).lineLimit(1)
        case .signedOut: Label("Installed, not signed in", systemImage: "exclamationmark.circle").foregroundStyle(.orange)
        case .installed: Label("Installed", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        case .missing, .checking: EmptyView()
        }
    }
}

/// Paste a key, pick a model, try it.
private struct KeyRow: View {
    @Environment(AIStatus.self) private var status
    let engine: AIEngine
    let detail: String
    @State private var draft = ""
    @State private var saved = false
    @State private var models: [String] = []
    @State private var model = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if saved {
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else if let page = AIKeys.keyPage(for: engine) {
                    Link("Get a key", destination: page)
                }
            }
            if saved {
                HStack {
                    ModelField(models: models, model: $model)
                    TestButton(engine: engine)
                    Button("Remove Key", role: .destructive) { save(nil) }.buttonStyle(.borderless)
                }
            } else {
                HStack {
                    SecureField("Paste your API key", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { save(draft) }
                    Button("Save") { save(draft) }.disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
        .padding(.vertical, 4)
        .task {
            saved = AIKeys.key(for: engine) != nil
            model = AIKeys.model(for: engine)
            if saved { await loadModels() }
        }
        .onChange(of: model) { AIKeys.setModel(model, for: engine); status.refresh() }
    }

    private func save(_ key: String?) {
        problem = nil
        do {
            try AIKeys.setKey(key, for: engine)
            saved = key != nil
            draft = ""
            status.refresh()
            if saved { Task { await loadModels() } } else { models = [] }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func loadModels() async {
        do {
            models = try await AI.models(for: engine)
            problem = nil
            if model.isEmpty || !models.contains(model), let suggestion = AI.suggestedModel(for: engine, in: models) {
                model = suggestion
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// An Ollama or LM Studio server on this Mac.
private struct LocalRow: View {
    @Environment(AIStatus.self) private var status
    @State private var url = AIKeys.baseURL(for: .local)
    @State private var models: [String] = []
    @State private var model = AIKeys.model(for: .local)
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Local model").font(.headline)
                Spacer()
                if !model.isEmpty, problem == nil {
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else if let page = AIKeys.keyPage(for: .local) {
                    Link("Get Ollama", destination: page)
                }
            }
            HStack {
                TextField("Server", text: $url, prompt: Text(AIKeys.defaultLocalURL))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { Task { await loadModels() } }
                Button("Find Models") { Task { await loadModels() } }
            }
            if !models.isEmpty || !model.isEmpty {
                HStack {
                    ModelField(models: models, model: $model)
                    TestButton(engine: .local)
                    if !model.isEmpty {
                        Button("Disconnect", role: .destructive) { model = ""; models = [] }.buttonStyle(.borderless)
                    }
                }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .onChange(of: model) { AIKeys.setModel(model, for: .local); status.refresh() }
    }

    private func loadModels() async {
        AIKeys.setLocalURL(url.isEmpty ? AIKeys.defaultLocalURL : url)
        do {
            models = try await AI.models(for: .local)
            problem = models.isEmpty ? "The server is running but has no models yet. With Ollama: ollama pull qwen3-coder" : nil
            if model.isEmpty || !models.contains(model) { model = models.first ?? "" }
        } catch {
            problem = "No server answered at \(AIKeys.baseURL(for: .local)). Start Ollama or LM Studio, then try again."
        }
    }
}

/// A menu of the models on offer, with a text field when the list is unknown.
private struct ModelField: View {
    let models: [String]
    @Binding var model: String

    var body: some View {
        if models.isEmpty {
            TextField("Model", text: $model).textFieldStyle(.roundedBorder)
        } else {
            Picker("Model", selection: $model) {
                if !models.contains(model) { Text(model.isEmpty ? "Choose…" : model).tag(model) }
                ForEach(models, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}

/// Sends a tiny request and shows how it went.
private struct TestButton: View {
    let engine: AIEngine
    @State private var state: String?
    @State private var running = false

    var body: some View {
        HStack(spacing: 6) {
            Button("Test") {
                running = true
                state = nil
                Task {
                    do {
                        let reply = try await AI.ask("Reply with the single word: ready", engine: engine)
                        state = "✓ " + reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)
                    } catch {
                        state = error.localizedDescription
                    }
                    running = false
                }
            }
            .disabled(running)
            if running { ProgressView().controlSize(.small) }
            if let state {
                Text(state).font(.callout).foregroundStyle(state.hasPrefix("✓") ? .green : .red)
                    .lineLimit(3).textSelection(.enabled).help(state)
            }
        }
    }
}
