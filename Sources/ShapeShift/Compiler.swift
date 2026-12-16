import CryptoKit
import Foundation
import ShapeShiftKit

struct CompileFailure: Error, Equatable { let message: String }

struct CompiledTool: Sendable {
    let library: URL
    let milliseconds: Int
}

/// Turns one Swift source file into a loadable library. Results are cached by content,
/// so launching, undoing and re-saving unchanged files cost nothing.
nonisolated enum Compiler {
    static let home = URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "ShapeShiftHome") as? String
                          ?? FileManager.default.currentDirectoryPath)
    /// Your tools live outside the source, so they are never part of the repository.
    /// Default ~/ShapeShift/Tools; `SHAPESHIFT_TOOLS=/some/folder ./build.sh` picks another.
    static let tools = URL(fileURLWithPath: (Bundle.main.object(forInfoDictionaryKey: "ShapeShiftTools") as? String)
        .flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/ShapeShift/Tools")
    /// How tools are written: the AI's instructions, kept with the source because they follow the kit's API.
    static let guide = home.appending(path: "ToolGuide.md")
    /// Copied into a new tools folder.
    static let starters = home.appending(path: "Starters")
    static let cache = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ShapeShift")
    #if arch(arm64)
    static let target = "arm64-apple-macosx26.0"
    #else
    static let target = "x86_64-apple-macosx26.0"
    #endif

    private static let kit = Bundle.main.resourceURL!.appending(path: "Kit").path
    private static let frameworks = Bundle.main.privateFrameworksURL!.path
    private static let stamp = (try? String(contentsOfFile: kit + "/stamp", encoding: .utf8)) ?? ""

    private static let toolchain = Task {
        async let swiftc = Shell.exec("/usr/bin/xcrun", ["-f", "swiftc"])
        async let sdk = Shell.exec("/bin/bash", [home.path + "/scripts/sdk.sh"])
        let (compiler, path) = await (swiftc, sdk)
        return (swiftc: compiler.text, sdk: path.text, ok: compiler.ok && path.ok)
    }
    static func warmUp() { _ = toolchain }

    /// Apple's Command Line Tools provide the compiler. Without them no tool can be built.
    static func hasToolchain() async -> Bool { await toolchain.value.ok }

    /// The name of the type conforming to `Tool`.
    static func toolType(in source: String) -> String? {
        source.firstMatch(of: /(?m)^\s*(?:public\s+)?struct\s+(\w+)\s*:\s*[^{]*\bTool\b/).map { String($0.1) }
    }

    static func key(for source: String) -> String {
        SHA256.hash(data: Data((stamp + source).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func cachedLibrary(for source: String) -> URL? {
        guard let type = toolType(in: source) else { return nil }
        let key = key(for: source)
        let url = cache.appending(path: "\(key)/\(type)_\(key).dylib")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func compile(_ source: String) async -> Result<CompiledTool, CompileFailure> {
        if let hit = cachedLibrary(for: source) { return .success(CompiledTool(library: hit, milliseconds: 0)) }
        guard let type = toolType(in: source) else {
            return .failure(CompileFailure(message: "No tool found. The file needs `struct SomeName: Tool { … }`."))
        }
        let start = ContinuousClock.now
        let key = key(for: source), module = "\(type)_\(key)"
        let files = FileManager.default
        let work = cache.appending(path: "tmp-\(UUID().uuidString)")
        defer { try? files.removeItem(at: work) }

        do {
            try files.createDirectory(at: work, withIntermediateDirectories: true)
            let main = work.appending(path: "\(type).swift"), entry = work.appending(path: "_Entry.swift")
            try source.write(to: main, atomically: false, encoding: .utf8)
            try """
            import ShapeShiftKit
            @_cdecl("shapeshift_entry") public func shapeshift_entry() -> UnsafeMutableRawPointer { ToolBox.export(\(type).self) }
            """.write(to: entry, atomically: false, encoding: .utf8)

            let (swiftc, sdk, ok) = await toolchain.value
            guard ok else {
                if files.isExecutableFile(atPath: swiftc) { return .failure(CompileFailure(message: sdk)) }
                return .failure(CompileFailure(message: "Apple's Command Line Tools are not installed, so tools cannot be compiled. Run `xcode-select --install` in Terminal, then relaunch ShapeShift."))
            }
            let output = work.appending(path: "\(module).dylib")
            let result = await Shell.exec(swiftc, [
                "-sdk", sdk, "-target", target, "-Onone", "-wmo",
                "-swift-version", "5", "-default-isolation", "MainActor", "-enable-upcoming-feature", "BareSlashRegexLiterals",
                "-parse-as-library", "-emit-library", "-module-name", module, "-suppress-warnings",
                "-diagnostic-style", "llvm", "-no-color-diagnostics",
                "-I", kit, "-L", frameworks, "-lShapeShiftKit", main.path, entry.path, "-o", output.path,
            ], in: work.path)
            guard result.ok else {
                let text = (result.stderr + result.stdout).replacingOccurrences(of: work.path + "/", with: "")
                return .failure(CompileFailure(message: text.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            // First load of a new library is validated by the system; do that here, off the main thread.
            let folder = cache.appending(path: key)
            try? files.removeItem(at: folder)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let library = folder.appending(path: output.lastPathComponent)
            try files.moveItem(at: output, to: library)
            _ = dlopen(library.path, RTLD_NOW | RTLD_LOCAL)
            let elapsed = ContinuousClock.now - start
            return .success(CompiledTool(library: library, milliseconds: Int(elapsed / .milliseconds(1))))
        } catch {
            return .failure(CompileFailure(message: error.localizedDescription))
        }
    }

    /// Tool metadata saved next to the library, so launch can list tools without loading them.
    static func savedInfo(for library: URL) -> ToolInfo? {
        (try? Data(contentsOf: infoURL(library))).flatMap { try? JSONDecoder().decode(ToolInfo.self, from: $0) }
    }
    static func save(_ info: ToolInfo, for library: URL) {
        try? JSONEncoder().encode(info).write(to: infoURL(library))
    }
    private static func infoURL(_ library: URL) -> URL {
        library.deletingLastPathComponent().appending(path: "info.json")
    }

    /// Drop cached builds that no current tool uses once they are a week old.
    static func cleanCache(keeping sources: [String]) {
        let keep = Set(sources.map(key))
        let files = FileManager.default
        let items = (try? files.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for item in items where !keep.contains(item.lastPathComponent) {
            let made = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
            if made < .now.addingTimeInterval(-7 * 86_400) { try? files.removeItem(at: item) }
        }
    }

    /// Load a library and read its entry point.
    @MainActor static func load(_ library: URL) -> Result<ToolBox, CompileFailure> {
        guard let handle = dlopen(library.path, RTLD_NOW | RTLD_LOCAL), let symbol = dlsym(handle, "shapeshift_entry") else {
            return .failure(CompileFailure(message: dlerror().map { String(cString: $0) } ?? "Could not load the tool."))
        }
        typealias Entry = @convention(c) () -> UnsafeMutableRawPointer
        let pointer = unsafeBitCast(symbol, to: Entry.self)()
        return .success(Unmanaged<ToolBox>.fromOpaque(pointer).takeRetainedValue())
    }
}
