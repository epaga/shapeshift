import AppKit
import SwiftUI
import ShapeShiftKit

/// One request to create or change something, from prompt to live.
@Observable
final class ForgeJob: Identifiable {
    enum Target: Equatable {
        case newTool
        case tool(String)
        case app
    }
    enum Stage: Equatable {
        case writing, compiling
        case fixing(Int)
        case live(Int)
        case failed(String)
        case cancelled

        var isRunning: Bool {
            switch self {
            case .writing, .compiling, .fixing: true
            case .live, .failed, .cancelled: false
            }
        }
    }

    let id = UUID()
    let prompt: String
    let attachments: [AIAttachment]
    let target: Target
    let engine: AIEngine
    let started = Date.now
    var stage: Stage = .writing { didSet { if !stage.isRunning { finished = .now } } }
    var finished: Date?
    var summary = ""
    /// The last few lines the model wrote.
    var tail = ""
    var resultID: String?
    @ObservationIgnored var previousSource: String?
    @ObservationIgnored var task: Task<Void, Never>?

    init(prompt: String, attachments: [AIAttachment], target: Target, engine: AIEngine) {
        self.prompt = prompt
        self.attachments = attachments
        self.target = target
        self.engine = engine
    }

    func receive(_ text: String) { tail = String((tail + text).suffix(900)) }
    func cancel() { task?.cancel() }
}

@Observable
final class Forge {
    private(set) var jobs: [ForgeJob] = []
    private let store: ToolStore
    private static let attempts = 3

    init(store: ToolStore) { self.store = store }

    func job(for tool: String) -> ForgeJob? { jobs.first { $0.target == .tool(tool) } }

    func dismiss(_ job: ForgeJob) { jobs.removeAll { $0 === job } }

    @discardableResult
    func start(_ prompt: String, attachments: [AIAttachment] = [], target: ForgeJob.Target, engine: AIEngine = .current) -> ForgeJob? {
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return nil }
        if target != .newTool {
            guard !jobs.contains(where: { $0.target == target && $0.stage.isRunning }) else { return nil }
            jobs.removeAll { $0.target == target }
        }
        let job = ForgeJob(prompt: prompt, attachments: attachments, target: target, engine: engine)
        jobs.insert(job, at: 0)
        job.task = Task {
            do {
                if target == .app { try await reshapeApp(job) } else { try await writeTool(job) }
            } catch {
                job.stage = Task.isCancelled || error is CancellationError ? .cancelled : .failed(error.localizedDescription)
            }
        }
        return job
    }

    func undo(_ job: ForgeJob) {
        guard case .tool(let id) = job.target, let source = job.previousSource else { return }
        try? store.install(source, as: id)
        dismiss(job)
    }

    // MARK: Tools

    private func writeTool(_ job: ForgeJob) async throws {
        let guide = try String(contentsOf: Compiler.guide, encoding: .utf8)
        var request: String
        var base: String?
        if case .tool(let id) = job.target, let entry = store.tool(id) {
            base = entry.source
            job.previousSource = entry.source
            request = """
            Change this existing tool.

            ```swift
            \(entry.source)
            ```

            Requested change: \(job.prompt)
            """
            if case .crashed(let trace) = entry.phase {
                request += "\n\nThe tool crashed the app. Backtrace:\n\(trace.prefix(5000))"
            } else if case .failed(let errors) = entry.phase {
                request += "\n\nIt currently fails to compile:\n\(errors.prefix(5000))"
            }
        } else {
            let names = store.tools.map(\.id).joined(separator: ", ")
            request = "Create a new tool.\n\nWhat it should do: \(job.prompt)\n\nType names already taken: \(names)"
        }

        for attempt in 1...Self.attempts {
            job.tail = ""
            let reply = try await AI.run(request, system: guide, attachments: job.attachments, engine: job.engine) { job.receive($0) }
            if attempt == 1 { job.summary = Reply.summary(reply) }

            let source: String
            do {
                source = try Reply.source(reply, applyingTo: base)
            } catch {
                guard attempt < Self.attempts else { throw error }
                job.stage = .fixing(attempt)
                request += "\n\nYour previous reply could not be used: \(error.localizedDescription) Reply with the complete file this time."
                continue
            }

            job.stage = .compiling
            switch await Compiler.compile(source) {
            case .success(let build):
                try Task.checkCancellation()
                try finish(job, source: source, milliseconds: build.milliseconds)
                return
            case .failure(let failure):
                guard attempt < Self.attempts else { throw AIError(message: "It still does not compile:\n\(failure.message)") }
                job.stage = .fixing(attempt)
                base = source
                request = """
                This tool does not compile. Fix the errors and keep everything else as it is.
                It was written for this request: \(job.prompt)

                ```swift
                \(source)
                ```

                Compiler errors:
                \(failure.message.prefix(5000))
                """
            }
        }
    }

    private func finish(_ job: ForgeJob, source: String, milliseconds: Int) throws {
        var source = source
        let id: String
        if case .tool(let existing) = job.target {
            id = existing
        } else {
            let type = Compiler.toolType(in: source) ?? "NewTool"
            var candidate = type, number = 2
            while store.tool(candidate) != nil { candidate = "\(type)\(number)"; number += 1 }
            if candidate != type, let word = try? Regex("\\b\(type)\\b") { source = source.replacing(word, with: candidate) }
            id = candidate
        }
        try store.install(source, as: id)
        job.resultID = id
        job.stage = .live(milliseconds)
        // Jump straight to the new tool, unless you have moved on to something else.
        if job.target == .newTool, store.route == .forge { store.route = .tool(id) }
    }

    // MARK: The app itself

    private func reshapeApp(_ job: ForgeJob) async throws {
        try History.snapshotApp()
        do {
            var request = """
            You are changing ShapeShift, the native macOS app in this folder. Read CLAUDE.md, then the files you need in Sources/.
            Make the change below and nothing more. Do not touch Starters/ or build/. The app rebuilds and relaunches when you finish.

            Requested change: \(job.prompt)
            """
            for attempt in 1...Self.attempts {
                job.tail = ""
                job.summary = try await AI.run(request, attachments: job.attachments, engine: job.engine, editing: Compiler.home.path) { job.receive($0) }
                try Task.checkCancellation()
                job.stage = .compiling
                let build = await AppBuild.build()
                if build.ok {
                    job.stage = .live(0)
                    return AppBuild.relaunch()
                }
                guard attempt < Self.attempts else { throw AIError(message: "The change does not build, so it was rolled back.\n\(build.text)") }
                job.stage = .fixing(attempt)
                request = """
                ShapeShift, the native macOS app in this folder, no longer builds after your change. Fix it.
                The change was: \(job.prompt)

                Errors:
                \((build.stderr + build.stdout).prefix(6000))
                """
            }
        } catch {
            try? History.restoreApp()
            throw error
        }
    }
}

enum AppBuild {
    static func build() async -> Shell.Result {
        await Shell.exec("/bin/bash", [Compiler.home.appending(path: "build.sh").path, "--no-launch"], in: Compiler.home.path)
    }

    static func relaunch() {
        let app = Shell.quote(Bundle.main.bundlePath)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.05; done; /usr/bin/open \(app)"]
        try? process.run()
        NSApp.terminate(nil)
    }

    static func revert() async throws {
        try History.restoreApp()
        let result = await build()
        guard result.ok else { throw AIError(message: result.text) }
        relaunch()
    }
}

/// Reads what the model sent back: a whole file, or search-and-replace edits.
nonisolated enum Reply {
    static func summary(_ reply: String) -> String {
        let cut = [reply.range(of: "```"), reply.range(of: "<<<<<<< SEARCH")].compactMap { $0?.lowerBound }.min() ?? reply.endIndex
        return reply[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func source(_ reply: String, applyingTo base: String?) throws -> String {
        let text = reply.replacingOccurrences(of: "\r\n", with: "\n")
        if text.contains("<<<<<<< SEARCH") {
            guard let base else { throw AIError(message: "It contained edits, but there is no file to edit yet.") }
            return try applyEdits(in: text, to: base)
        }
        // The last fenced block wins, in case the model corrected itself.
        guard let open = text.range(of: "```swift", options: .backwards) else {
            throw AIError(message: "It contained no Swift code.")
        }
        let body = text[open.upperBound...]
        let end = body.range(of: "\n```")?.lowerBound ?? body.endIndex
        return body[..<end].trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private static func applyEdits(in text: String, to base: String) throws -> String {
        var result = base
        for part in text.components(separatedBy: "<<<<<<< SEARCH\n").dropFirst() {
            guard let end = part.range(of: ">>>>>>> REPLACE") else { throw AIError(message: "An edit block was not finished.") }
            let block = "\n" + part[..<end.lowerBound]
            guard let middle = block.range(of: "\n=======\n") else { throw AIError(message: "An edit block had no ======= line.") }
            let search = String(block[..<middle.lowerBound].dropFirst())
            var replacement = String(block[middle.upperBound...])
            if replacement.hasSuffix("\n") { replacement.removeLast() }
            let hits = result.ranges(of: search)
            guard !search.isEmpty, hits.count == 1 else {
                throw AIError(message: "A SEARCH block matched \(hits.count) places instead of one.")
            }
            result.replaceSubrange(hits[0], with: replacement)
        }
        return result
    }
}
