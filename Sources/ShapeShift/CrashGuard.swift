import Darwin
import Foundation

/// Tools run inside the app, so a tool that crashes takes the app with it. The guard writes down
/// the backtrace and relaunches; the next launch switches the offending tool off and offers a fix.
@MainActor
enum CrashGuard {
    struct Report { let tool: String; let trace: String }

    private static let file = Compiler.cache.appending(path: "crash.txt")
    private static let activeFile = Compiler.cache.appending(path: "active.txt")

    static func install() {
        try? FileManager.default.createDirectory(at: Compiler.cache, withIntermediateDirectories: true)
        // Everything the handler needs is prepared now: it must not allocate.
        crashPath = strdup(file.path)
        let script = "sleep 0.4; /usr/bin/open -n \(shellQuoted(Bundle.main.bundlePath))"
        relaunchArguments = .allocate(capacity: 4)
        relaunchArguments![0] = strdup("/bin/sh")
        relaunchArguments![1] = strdup("-c")
        relaunchArguments![2] = strdup(script)
        relaunchArguments![3] = nil
        launchTime = time(nil)

        var stack = stack_t()
        stack.ss_size = 256 * 1024
        stack.ss_sp = malloc(stack.ss_size)
        sigaltstack(&stack, nil)

        var action = sigaction()
        action.__sigaction_u.__sa_handler = crashHandler
        action.sa_flags = Int32(SA_ONSTACK) | Int32(bitPattern: UInt32(SA_RESETHAND))
        for signal in [SIGILL, SIGTRAP, SIGSEGV, SIGBUS, SIGABRT, SIGFPE] { sigaction(signal, &action, nil) }
        Darwin.signal(SIGPIPE, SIG_IGN)
    }

    static func setActive(_ tool: String?) {
        try? (tool ?? "").write(to: activeFile, atomically: false, encoding: .utf8)
    }

    /// The crash from the previous run, if there was one.
    static func takeReport() -> Report? {
        defer { try? FileManager.default.removeItem(at: file) }
        guard let trace = try? String(contentsOf: file, encoding: .utf8), !trace.isEmpty else { return nil }
        // Prefer the tool library named in the backtrace; otherwise suspect the one on screen.
        if let match = trace.firstMatch(of: /(\w+)_[0-9a-f]{16}\.dylib/) {
            return Report(tool: String(match.1), trace: trace)
        }
        let active = (try? String(contentsOf: activeFile, encoding: .utf8)) ?? ""
        return Report(tool: active, trace: trace)
    }
}

nonisolated private func shellQuoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

nonisolated(unsafe) private var crashPath: UnsafeMutablePointer<CChar>?
nonisolated(unsafe) private var relaunchArguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
nonisolated(unsafe) private var launchTime: time_t = 0
nonisolated(unsafe) private var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 64)

nonisolated private let crashHandler: @convention(c) (Int32) -> Void = { signal in
    if let crashPath {
        let descriptor = open(crashPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if descriptor >= 0 {
            let count = backtrace(&frames, 64)
            backtrace_symbols_fd(&frames, count, descriptor)
            close(descriptor)
        }
    }
    // A crash right after launch is probably not a tool's fault; relaunching would loop.
    if let relaunchArguments, time(nil) - launchTime > 3 {
        var pid: pid_t = 0
        posix_spawn(&pid, "/bin/sh", nil, nil, relaunchArguments, environ)
        _exit(1)
    }
    raise(signal)
}
