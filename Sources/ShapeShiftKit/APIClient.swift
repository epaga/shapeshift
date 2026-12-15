import Foundation

/// API keys, models and addresses for the engines that talk to an API directly.
/// Keys live in a file only your user account can read, in Application Support.
public enum AIKeys {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: [String: String]?

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ShapeShift")
    }
    private static var file: URL { folder.appending(path: "ai-keys.json") }

    public static func key(for engine: AIEngine) -> String? {
        lock.withLock {
            if cached == nil {
                cached = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            }
            return cached?[engine.rawValue].flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    public static func setKey(_ key: String?, for engine: AIEngine) throws {
        try lock.withLock {
            var keys = cached ?? (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            keys[engine.rawValue] = key?.trimmingCharacters(in: .whitespacesAndNewlines)
            let files = FileManager.default
            try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(keys).write(to: file, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            cached = keys
        }
    }

    public static func model(for engine: AIEngine) -> String {
        UserDefaults.standard.string(forKey: "aiModel.\(engine.rawValue)") ?? (engine == .anthropic ? "claude-opus-5-5" : "")
    }

    public static func setModel(_ model: String, for engine: AIEngine) {
        UserDefaults.standard.set(model.trimmingCharacters(in: .whitespaces), forKey: "aiModel.\(engine.rawValue)")
    }

    public static let defaultLocalURL = "http://localhost:11434/v1"

    /// Fixed per provider. Any of them can be pointed elsewhere (a proxy or gateway) with
    /// `defaults write <bundle id> aiBaseURL.<engine> <url>`.
    public static func baseURL(for engine: AIEngine) -> String {
        if engine != .local, let custom = UserDefaults.standard.string(forKey: "aiBaseURL.\(engine.rawValue)"), !custom.isEmpty {
            return custom
        }
        return switch engine {
        case .anthropic: "https://api.anthropic.com/v1"
        case .openai: "https://api.openai.com/v1"
        case .google: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: "https://openrouter.ai/api/v1"
        default: UserDefaults.standard.string(forKey: "aiBaseURL.local") ?? defaultLocalURL
        }
    }

    public static func setLocalURL(_ url: String) {
        UserDefaults.standard.set(url.trimmingCharacters(in: .whitespaces), forKey: "aiBaseURL.local")
    }

    /// Where to create a key.
    public static func keyPage(for engine: AIEngine) -> URL? {
        switch engine {
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")
        case .openai: URL(string: "https://platform.openai.com/api-keys")
        case .google: URL(string: "https://aistudio.google.com/apikey")
        case .openrouter: URL(string: "https://openrouter.ai/settings/keys")
        default: URL(string: "https://ollama.com/download")
        }
    }
}

/// Streams a reply from the Anthropic Messages API or any OpenAI-compatible chat API.
enum APIClient {
    private struct HTTPFailure: Error { let status: Int; let message: String }

    static func complete(
        _ prompt: String, system: String?, engine: AIEngine, onText: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String {
        let model = AIKeys.model(for: engine)
        guard !model.isEmpty else {
            throw AIError(message: "Pick a model for \(engine.title) in Settings (⌘,).")
        }
        do {
            do {
                return try await send(prompt, system: system, engine: engine, model: model, extras: true, onText: onText)
            } catch let failure as HTTPFailure where failure.status == 400 && hasExtras(engine, model) {
                // An older model may not know the optional settings. Ask once more without them.
                return try await send(prompt, system: system, engine: engine, model: model, extras: false, onText: onText)
            }
        } catch let failure as HTTPFailure {
            throw AIError(message: explain(failure, engine: engine, model: model))
        } catch let error as URLError where error.code != .cancelled {
            throw AIError(message: engine == .local
                ? "Could not reach \(AIKeys.baseURL(for: engine)). Is Ollama or LM Studio running?"
                : "Could not reach \(engine.title): \(error.localizedDescription)")
        }
    }

    /// The models this key can use, best guesses first.
    static func models(for engine: AIEngine) async throws -> [String] {
        var request = URLRequest(url: URL(string: AIKeys.baseURL(for: engine) + (engine == .anthropic ? "/models?limit=200" : "/models"))!)
        request.timeoutInterval = 20
        authorize(&request, engine: engine)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw AIError(message: explain(HTTPFailure(status: status, message: errorMessage(in: data)), engine: engine, model: ""))
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let ids = (json?["data"] as? [[String: Any]] ?? json?["models"] as? [[String: Any]] ?? [])
            .compactMap { ($0["id"] ?? $0["name"]) as? String }
            .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
        return ids.filter { usable($0, engine: engine) }
    }

    /// A sensible default among `models`.
    static func suggestedModel(for engine: AIEngine, in models: [String]) -> String? {
        func best(_ candidates: [String]) -> String? {
            // Highest version number, then the plainest name (no -mini, -pro, dates).
            candidates.max { a, b in
                let va = version(a), vb = version(b)
                return va != vb ? va < vb : a.count > b.count
            }
        }
        switch engine {
        case .anthropic:
            return models.contains("claude-opus-5-5") ? "claude-opus-5-5" : best(models.filter { $0.contains("opus") }) ?? models.first
        case .openai:
            return best(models.filter { $0.wholeMatch(of: /gpt-\d+(\.\d+)?/) != nil }) ?? best(models.filter { $0.hasPrefix("gpt-") }) ?? models.first
        case .google:
            return best(models.filter { $0.contains("flash") && !$0.contains("lite") }) ?? models.first
        case .openrouter:
            return best(models.filter { $0.hasPrefix("anthropic/claude-opus") }) ?? models.first
        default:
            return models.first
        }
    }

    // MARK: Requests

    private static func hasExtras(_ engine: AIEngine, _ model: String) -> Bool { engine == .anthropic }

    private static func authorize(_ request: inout URLRequest, engine: AIEngine) {
        let key = AIKeys.key(for: engine) ?? ""
        if engine == .anthropic {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        } else if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if engine == .openrouter { request.setValue("ShapeShift", forHTTPHeaderField: "X-Title") }
    }

    private static func send(
        _ prompt: String, system: String?, engine: AIEngine, model: String, extras: Bool,
        onText: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String {
        let anthropic = engine == .anthropic
        var request = URLRequest(url: URL(string: AIKeys.baseURL(for: engine) + (anthropic ? "/messages" : "/chat/completions"))!)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        authorize(&request, engine: engine)

        var body: [String: Any] = ["model": model, "stream": true]
        if anthropic {
            body["max_tokens"] = 64000
            body["messages"] = [["role": "user", "content": prompt]]
            if let system { body["system"] = system }
            if extras {
                // Low effort keeps replies fast; tools are small. On a policy decline, another model takes over.
                body["output_config"] = ["effort": "low"]
                if ["claude-opus-5-5", "claude-sonnet-5-5", "claude-opus-5", "claude-fable-5-2", "claude-fable-5-1"].contains(model) {
                    body["fallbacks"] = "default"
                    request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
                }
            }
        } else {
            var messages: [[String: String]] = []
            if let system { messages.append(["role": "system", "content": system]) }
            messages.append(["role": "user", "content": prompt])
            body["messages"] = messages
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count > 20_000 { break } }
            throw HTTPFailure(status: status, message: errorMessage(in: data))
        }

        var text = ""
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
            if let error = json["error"] as? [String: Any] {
                throw AIError(message: "\(engine.title): \(error["message"] as? String ?? "the reply stopped with an error.")")
            }
            var piece: String?
            if anthropic {
                if let delta = json["delta"] as? [String: Any] {
                    if delta["type"] as? String == "text_delta" { piece = delta["text"] as? String }
                    if delta["stop_reason"] as? String == "refusal" {
                        throw AIError(message: "\(engine.title) declined this request. Try rewording it.")
                    }
                }
            } else if let choices = json["choices"] as? [[String: Any]],
                      let delta = choices.first?["delta"] as? [String: Any] {
                piece = delta["content"] as? String
            }
            if let piece, !piece.isEmpty {
                text += piece
                await onText?(piece)
            }
        }
        try Task.checkCancellation()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError(message: "\(engine.title) returned nothing.")
        }
        return text
    }

    // MARK: Helpers

    private static func errorMessage(in data: Data) -> String {
        let json = try? JSONSerialization.jsonObject(with: data)
        let object = (json as? [String: Any]) ?? ((json as? [[String: Any]])?.first)
        if let error = object?["error"] as? [String: Any], let message = error["message"] as? String { return message }
        if let message = object?["error"] as? String { return message }
        if let message = object?["message"] as? String { return message }
        return String(decoding: data.prefix(600), as: UTF8.self)
    }

    private static func explain(_ failure: HTTPFailure, engine: AIEngine, model: String) -> String {
        let detail = failure.message.isEmpty ? "" : "\n\(failure.message)"
        switch failure.status {
        case 401, 403: return "\(engine.title) did not accept the API key. Check it in Settings (⌘,).\(detail)"
        case 404: return "\(engine.title) does not know the model “\(model)”. Pick another one in Settings (⌘,).\(detail)"
        case 402, 429: return "\(engine.title) says you hit a rate limit or are out of credit.\(detail)"
        default: return "\(engine.title) answered with error \(failure.status).\(detail)"
        }
    }

    private static func usable(_ id: String, engine: AIEngine) -> Bool {
        let lower = id.lowercased()
        let skip = ["embed", "tts", "whisper", "dall-e", "image", "audio", "realtime", "transcribe", "moderation",
                    "search", "davinci", "babbage", "computer-use", "sora", "aqa", "imagen", "veo", "live", "native"]
        switch engine {
        case .openai, .google: return !skip.contains { lower.contains($0) } && (engine != .google || lower.contains("gemini"))
        default: return true
        }
    }

    private static func version(_ id: String) -> Double {
        let tail = id.split(separator: "/").last.map(String.init) ?? id
        guard let match = tail.firstMatch(of: /(\d+)(?:[.-](\d{1,2})(?!\d))?/) else { return 0 }
        return Double("\(match.1).\(match.2 ?? "0")") ?? 0
    }
}

extension AI {
    /// The models an API engine offers, for Settings.
    public static func models(for engine: AIEngine) async throws -> [String] {
        try await APIClient.models(for: engine)
    }

    public static func suggestedModel(for engine: AIEngine, in models: [String]) -> String? {
        APIClient.suggestedModel(for: engine, in: models)
    }
}
