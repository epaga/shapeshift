import Foundation

/// Runs commands off the main thread with the user's real PATH.
public enum Shell {
    public struct Result: Sendable {
        public let stdout: String
        public let stderr: String
        public let status: Int32
        public var ok: Bool { status == 0 }
        /// Trimmed stdout, or stderr when stdout is empty.
        public var text: String {
            let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return out.isEmpty ? stderr.trimmingCharacters(in: .whitespacesAndNewlines) : out
        }
    }

    /// Run a zsh command line. `onLine` is called on the main actor for every line of stdout as it arrives.
    @discardableResult
    public static func run(
        _ command: String, in directory: String? = nil, input: String? = nil,
        onLine: (@MainActor @Sendable (String) -> Void)? = nil
    ) async -> Result {
        await exec("/bin/zsh", ["-c", command], in: directory, input: input, onLine: onLine)
    }

    /// Run an executable directly. Arguments need no quoting. Cancelling the task terminates the process.
    @discardableResult
    public static func exec(
        _ executable: String, _ arguments: [String] = [], in directory: String? = nil, input: String? = nil,
        onLine: (@MainActor @Sendable (String) -> Void)? = nil
    ) async -> Result {
        let job = Job()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: job.run(executable, arguments, directory, input, onLine))
                }
            }
        } onCancel: {
            job.cancel()
        }
    }

    /// Quote a value for safe use inside a `run` command line.
    public static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: Environment

    static let pathKey = "loginShellPATH"

    public static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for key in env.keys where key == "CLAUDECODE" || key.hasPrefix("CLAUDE_CODE_") { env[key] = nil }
        let home = NSHomeDirectory()
        let login = UserDefaults.standard.string(forKey: pathKey) ?? ""
        let extra = ["\(home)/.local/bin", "\(home)/bin", "/opt/homebrew/bin", "/usr/local/bin",
                     "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        let parts = login.split(separator: ":").map(String.init)
            + (env["PATH"] ?? "").split(separator: ":").map(String.init) + extra
        env["PATH"] = parts.filter { seen.insert($0).inserted }.joined(separator: ":")
        return env
    }

    /// Full path of a command on the user's PATH.
    public static func which(_ name: String) -> String? {
        (environment["PATH"] ?? "").split(separator: ":").lazy
            .map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// GUI apps start with a bare PATH, so ask the login shell once per launch and remember the answer.
    public static func refreshLoginPath() async {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let result = await exec(shell, ["-lic", "printf '\\n@@PATH@@%s\\n' \"$PATH\""])
        if let line = result.stdout.split(separator: "\n").last(where: { $0.hasPrefix("@@PATH@@") }) {
            UserDefaults.standard.set(String(line.dropFirst(8)), forKey: pathKey)
        }
    }
}

private final class Job: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private var cancelled = false

    func cancel() {
        lock.withLock {
            cancelled = true
            if process.isRunning { process.terminate() }
        }
    }

    func run(_ executable: String, _ arguments: [String], _ directory: String?, _ input: String?,
             _ onLine: (@MainActor @Sendable (String) -> Void)?) -> Shell.Result {
        let out = Pipe(), err = Pipe(), stdin = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = Shell.environment
        process.currentDirectoryURL = URL(fileURLWithPath: directory ?? NSHomeDirectory())
        process.standardOutput = out
        process.standardError = err
        if input == nil { process.standardInput = FileHandle.nullDevice } else { process.standardInput = stdin }

        do {
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try process.run()
            }
        } catch {
            return Shell.Result(stdout: "", stderr: error.localizedDescription, status: -1)
        }

        let group = DispatchGroup()
        let errors = Buffer()
        DispatchQueue.global().async(group: group) {
            errors.data = err.fileHandleForReading.readDataToEndOfFile()
        }
        if let input {
            DispatchQueue.global().async(group: group) {
                try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                try? stdin.fileHandleForWriting.close()
            }
        }

        var all = Data()
        if let onLine {
            var pending = Data()
            let emit: (Data) -> Void = { data in
                let line = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { MainActor.assumeIsolated { onLine(line) } }
            }
            while case let chunk = out.fileHandleForReading.availableData, !chunk.isEmpty {
                all.append(chunk)
                pending.append(chunk)
                while let newline = pending.firstIndex(of: 10) {
                    emit(Data(pending[pending.startIndex..<newline]))
                    pending = Data(pending[(newline + 1)...])
                }
            }
            if !pending.isEmpty { emit(pending) }
        } else {
            all = out.fileHandleForReading.readDataToEndOfFile()
        }
        group.wait()
        process.waitUntilExit()
        return Shell.Result(stdout: String(decoding: all, as: UTF8.self),
                            stderr: String(decoding: errors.data, as: UTF8.self),
                            status: process.terminationStatus)
    }

    private final class Buffer: @unchecked Sendable { var data = Data() }
}
