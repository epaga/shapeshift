import Foundation

/// Every way ShapeShift can reach an AI: a subscription through its command line app,
/// an API key, a model on this Mac, or any command you like.
public enum AIEngine: String, CaseIterable, Identifiable, Sendable {
    case sonnet, opus, haiku, codex, gemini
    case anthropic, openai, google, openrouter, local
    case custom

    public enum Kind: Sendable { case subscription, apiKey, custom }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sonnet: "Claude Sonnet"
        case .opus: "Claude Opus"
        case .haiku: "Claude Haiku"
        case .codex: "ChatGPT (Codex)"
        case .gemini: "Gemini CLI"
        case .anthropic: "Anthropic API"
        case .openai: "OpenAI API"
        case .google: "Google Gemini API"
        case .openrouter: "OpenRouter"
        case .local: "Local model"
        case .custom: "Custom command"
        }
    }

    public var kind: Kind {
        switch self {
        case .sonnet, .opus, .haiku, .codex, .gemini: .subscription
        case .anthropic, .openai, .google, .openrouter, .local: .apiKey
        case .custom: .custom
        }
    }

    public var isClaude: Bool { self == .sonnet || self == .opus || self == .haiku }

    /// The command line app a subscription engine runs.
    public var command: String? {
        switch self {
        case .sonnet, .opus, .haiku: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        default: nil
        }
    }

    /// Only the coding agents can change ShapeShift's own source.
    public var canEditFiles: Bool { isClaude || self == .codex }

    /// Can search the web and read pages, when that is allowed in Settings.
    public var canBrowse: Bool { self != .local && self != .custom }

    /// Installed, or has what it needs to run. Cheap enough to call from a view.
    public var isAvailable: Bool {
        switch kind {
        case .subscription: Shell.which(command ?? "") != nil
        case .apiKey: self == .local ? !AIKeys.model(for: self).isEmpty : AIKeys.key(for: self) != nil
        case .custom: !(UserDefaults.standard.string(forKey: Self.customCommandKey) ?? "")
            .trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    public static var available: [AIEngine] { allCases.filter(\.isAvailable) }

    public static let defaultsKey = "aiEngine"
    public static let customCommandKey = "aiCustomCommand"

    /// The engine picked in the app. Tools use the same one.
    public static var current: AIEngine {
        if let saved = AIEngine(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? ""), saved.isAvailable {
            return saved
        }
        return available.first ?? .sonnet
    }
}

public struct AIError: LocalizedError, Sendable {
    public let message: String
    public init(message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Talks to whichever AI you connected in Settings.
public enum AI {
    public static let webAccessKey = "aiWebAccess"

    /// Whether the AI may search the web and read pages while it answers. Off until you allow it in Settings.
    public static var webAccess: Bool { UserDefaults.standard.bool(forKey: webAccessKey) }

    /// Ask a question and get text back. `onText` receives the reply piece by piece while it streams.
    public static func ask(
        _ prompt: String, system: String? = nil, attachments: [AIAttachment] = [], engine: AIEngine = .current,
        onText: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> String {
        try await run(prompt, system: system, attachments: attachments, engine: engine, onText: onText)
    }

    /// - Parameter editing: when set, the agent may read and change files inside that folder.
    ///   Only engines with `canEditFiles` support it.
    public static func run(
        _ prompt: String, system: String? = nil, attachments: [AIAttachment] = [], engine: AIEngine, editing folder: String? = nil,
        onText: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> String {
        if folder != nil, !engine.canEditFiles {
            throw AIError(message: "\(engine.title) cannot change files. Pick Claude or ChatGPT (Codex) for this.")
        }
        let web = webAccess && engine.canBrowse
        let payload = AIPayload(prompt, attachments, nativePDF: engine.isClaude || engine == .anthropic)
        if engine == .custom, !payload.images.isEmpty {
            throw AIError(message: "A custom command only gets text, so it cannot see images. Pick another AI for this.")
        }
        if engine.kind == .apiKey {
            return try await APIClient.complete(payload, web: web, system: system, engine: engine, onText: onText)
        }
        var executable = ""
        if let command = engine.command {
            guard let path = Shell.which(command) else {
                throw AIError(message: "\(engine.title) is not set up yet. Open Settings (⌘,) to connect it.")
            }
            executable = path
        }

        let directory = folder ?? NSTemporaryDirectory()
        let scratch = URL.temporaryDirectory.appending(path: "ShapeShift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let combined = [system, payload.prompt].compactMap { $0 }.joined(separator: "\n\n---\n\n")
        let parser = StreamParser(engine: engine, onText: onText)
        let result: Shell.Result

        switch engine {
        case .sonnet, .opus, .haiku:
            // Safe mode skips plugins, hooks and MCP servers, so it starts quickly.
            let webTools = web ? ["WebSearch", "WebFetch"] : []
            let tools = (folder == nil ? [] : ["Read", "Edit", "Write", "Glob", "Grep"]) + webTools
            var args = ["-p", "--safe-mode", "--no-session-persistence", "--model", engine.rawValue,
                        "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                        "--input-format", "stream-json", "--tools", tools.joined(separator: ",")]
            if web { args += ["--allowedTools", webTools.joined(separator: ",")] }
            if engine != .haiku { args += ["--effort", folder == nil ? "low" : "medium"] }
            if folder != nil { args += ["--permission-mode", "acceptEdits"] }
            if let system { args += ["--system-prompt", system] }
            let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": payload.anthropicContent]]
            let input = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self) + "\n"
            result = await Shell.exec(executable, args, in: directory, input: input) { parser.consume($0) }
        case .codex:
            let images = try payload.writeImages(to: scratch).map { "--image=\($0.path)" }
            let args = ["exec", "--json", "--ephemeral", "--skip-git-repo-check",
                        "-c", "model_reasoning_effort=\"\(folder == nil ? "low" : "medium")\"",
                        "-c", "web_search=\"\(web ? "live" : "disabled")\"",
                        "-s", folder == nil ? "read-only" : "workspace-write", "-C", directory] + images + ["-"]
            result = await Shell.exec(executable, args, in: directory, input: combined) { parser.consume($0) }
        case .gemini:
            // The prompt goes in on stdin; -p answers once, asks nothing and prints plain text.
            // It runs in its own folder, where it can open the images, with settings that allow or remove its web tools.
            let names = try payload.writeImages(to: scratch).map(\.lastPathComponent)
            let webTools = ["google_web_search", "web_fetch"]
            let settings: [String: Any] = web ? ["tools": ["allowed": webTools]] : ["tools": ["exclude": webTools], "excludeTools": webTools]
            let file = scratch.appending(path: "settings.json")
            try JSONSerialization.data(withJSONObject: settings).write(to: file)
            let look = names.isEmpty ? "" : "First look at the attached images with your read_file tool: \(names.joined(separator: ", ")). Then: "
            result = await Shell.exec("/usr/bin/env", ["GEMINI_CLI_SYSTEM_SETTINGS_PATH=\(file.path)", executable,
                                                       "-p", look + "Follow the instructions above."],
                                      in: scratch.path, input: combined) { parser.consume($0) }
        default:
            let command = UserDefaults.standard.string(forKey: AIEngine.customCommandKey) ?? ""
            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AIError(message: "Enter a custom command in Settings first. It gets the prompt on stdin and prints its reply.")
            }
            result = await Shell.run(command, in: directory, input: combined) { parser.consume($0) }
        }

        try Task.checkCancellation()
        // Lines are delivered through the main queue, so by now a hop guarantees they have all been parsed.
        let (text, failure) = await withCheckedContinuation { continuation in
            DispatchQueue.main.async { MainActor.assumeIsolated { continuation.resume(returning: parser.finish()) } }
        }
        if let failure { throw AIError(message: failure) }
        guard result.ok, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError(message: result.stderr.isEmpty
                          ? "\(engine.title) returned nothing (exit \(result.status)). Check that it is signed in, in Settings (⌘,)."
                          : String(result.stderr.suffix(1200)))
        }
        return text
    }
}

/// Turns each command line app's output format into plain text. Only touched on the main actor.
private final class StreamParser: @unchecked Sendable {
    private let engine: AIEngine
    private let onText: (@MainActor @Sendable (String) -> Void)?
    private var text = ""
    private var final: String?
    private var failure: String?

    init(engine: AIEngine, onText: (@MainActor @Sendable (String) -> Void)?) {
        self.engine = engine
        self.onText = onText
    }

    @MainActor func finish() -> (String, String?) { (final ?? text, failure) }

    @MainActor private func add(_ piece: String) {
        text += piece
        onText?(piece)
    }

    @MainActor func consume(_ line: String) {
        if engine == .custom || engine == .gemini { return add(line + "\n") }
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return }

        switch type {
        // Claude
        case "stream_event":
            guard let event = json["event"] as? [String: Any] else { return }
            if let delta = event["delta"] as? [String: Any], let piece = delta["text"] as? String {
                add(piece)
            } else if let block = event["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                add("\n› \(block["name"] as? String ?? "tool")\n")
            }
        case "result":
            let reply = json["result"] as? String ?? ""
            if json["is_error"] as? Bool == true { failure = reply.isEmpty ? "Claude reported an error." : reply }
            else { final = reply }
        // Codex
        case "item.completed":
            guard let item = json["item"] as? [String: Any] else { return }
            switch item["type"] as? String {
            case "agent_message":
                let message = item["text"] as? String ?? ""
                final = message
                add(message + "\n")
            case "reasoning": onText?((item["text"] as? String ?? "") + "\n")
            case "command_execution": onText?("› \(item["command"] as? String ?? "")\n")
            case "web_search": onText?("› web \(item["query"] as? String ?? "")\n")
            case "file_change": onText?("› edited files\n")
            default: break
            }
        case "turn.failed":
            failure = (json["error"] as? [String: Any])?["message"] as? String ?? "Codex reported an error."
        default: break
        }
    }
}
