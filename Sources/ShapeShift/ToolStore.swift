import AppKit
import CoreServices
import SwiftUI
import ShapeShiftKit

@Observable
final class ToolEntry: Identifiable {
    enum Phase: Equatable {
        case ready, compiling
        case failed(String)
        case crashed(String)
    }

    let id: String
    var info: ToolInfo
    var phase: Phase = .compiling
    /// Bumped whenever a new build goes live.
    var generation = 0
    var buildTime: Int?

    @ObservationIgnored var source = ""
    @ObservationIgnored var library: URL?
    /// The live view. Kept alive while you visit other tools, so switching is instant and nothing is lost.
    @ObservationIgnored var view: NSView?

    init(id: String) {
        self.id = id
        info = ToolInfo(name: id, icon: "hammer.fill", tint: .gray)
    }

    var url: URL { Compiler.tools.appending(path: "\(id).swift") }
}

enum Route: Hashable {
    case forge
    case tool(String)
}

@Observable
final class ToolStore {
    private(set) var tools: [ToolEntry] = []
    private(set) var current: ToolEntry?
    private(set) var loaded = false
    var route: Route = .forge {
        didSet {
            guard route != oldValue else { return }
            UserDefaults.standard.set(current(for: route)?.id, forKey: "lastTool")
            activate()
        }
    }

    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var crash: CrashGuard.Report?

    func start() {
        guard watcher == nil else { return }
        crash = CrashGuard.takeReport()
        prepareToolsFolder()
        Compiler.warmUp()
        sync()
        loaded = true
        if let last = UserDefaults.standard.string(forKey: "lastTool"), tool(last) != nil { route = .tool(last) }
        watcher = FolderWatcher(Compiler.tools) { [weak self] in self?.sync() }

        let sources = tools.map(\.source)
        Task.detached(priority: .background) {
            Compiler.cleanCache(keeping: sources)
            await Shell.refreshLoginPath()
        }
    }

    /// A new tools folder starts with the starter tools. The guide is copied in on every launch, so a coding
    /// agent opened in that folder (Claude Code, Codex) knows how tools are written.
    private func prepareToolsFolder() {
        let files = FileManager.default
        let tools = Compiler.tools
        if !files.fileExists(atPath: tools.path) {
            try? files.createDirectory(at: tools, withIntermediateDirectories: true)
            let starters = (try? files.contentsOfDirectory(at: Compiler.starters, includingPropertiesForKeys: nil)) ?? []
            for starter in starters where starter.pathExtension == "swift" {
                try? files.copyItem(at: starter, to: tools.appending(path: starter.lastPathComponent))
            }
        }
        if let guide = try? String(contentsOf: Compiler.guide, encoding: .utf8) {
            let copy = tools.appending(path: "CLAUDE.md")
            let text = "<!-- Copied from \(Compiler.guide.path) on every launch. Edit that file instead. -->\n\n" + guide
            if (try? String(contentsOf: copy, encoding: .utf8)) != text { try? text.write(to: copy, atomically: true, encoding: .utf8) }
            let agents = tools.appending(path: "AGENTS.md")
            if (try? files.destinationOfSymbolicLink(atPath: agents.path)) == nil {
                try? files.createSymbolicLink(atPath: agents.path, withDestinationPath: "CLAUDE.md")
            }
        }
    }

    func tool(_ id: String) -> ToolEntry? { tools.first { $0.id == id } }

    private func current(for route: Route) -> ToolEntry? {
        if case .tool(let id) = route { tool(id) } else { nil }
    }

    // MARK: Files → tools

    /// Bring the list in line with what is on disk. Only files whose contents changed are rebuilt.
    func sync() {
        let urls = ((try? FileManager.default.contentsOfDirectory(at: Compiler.tools, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "swift" && !$0.lastPathComponent.hasPrefix(".") }
        let ids = Set(urls.map { $0.deletingPathExtension().lastPathComponent })

        if tools.contains(where: { !ids.contains($0.id) }) {
            tools.removeAll { !ids.contains($0.id) }
            if let current, !ids.contains(current.id) { route = .forge }
        }
        for url in urls {
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let id = url.deletingPathExtension().lastPathComponent
            if let entry = tool(id) {
                if entry.source != source { rebuild(entry, source: source) }
            } else {
                let entry = ToolEntry(id: id)
                tools.append(entry)
                if let crash, crash.tool == id || crash.tool == Compiler.toolType(in: source) {
                    self.crash = nil
                    entry.source = source
                    entry.phase = .crashed(crash.trace)
                    if let library = Compiler.cachedLibrary(for: source), let info = Compiler.savedInfo(for: library) {
                        entry.info = info
                    }
                } else {
                    rebuild(entry, source: source)
                }
            }
        }
        sort()
    }

    private func sort() {
        let sorted = tools.sorted { $0.info.name.localizedStandardCompare($1.info.name) == .orderedAscending }
        if sorted.map(\.id) != tools.map(\.id) { tools = sorted }
    }

    func rebuild(_ entry: ToolEntry, source: String? = nil) {
        let source = source ?? entry.source
        entry.source = source
        // Seen this exact source before: list it now and load it when it is opened.
        if let library = Compiler.cachedLibrary(for: source), let info = Compiler.savedInfo(for: library) {
            return goLive(entry, library: library, info: info)
        }
        entry.phase = .compiling
        Task {
            let result = await Compiler.compile(source)
            guard entry.source == source else { return }  // a newer save won
            switch result {
            case .failure(let failure): entry.phase = .failed(failure.message)
            case .success(let build):
                entry.buildTime = build.milliseconds
                switch Compiler.load(build.library) {
                case .failure(let failure): entry.phase = .failed(failure.message)
                case .success(let box):
                    Compiler.save(box.info, for: build.library)
                    goLive(entry, library: build.library, info: box.info)
                }
            }
        }
    }

    private func goLive(_ entry: ToolEntry, library: URL, info: ToolInfo) {
        entry.library = library
        entry.view = nil
        entry.info = info
        entry.phase = .ready
        History.record(entry.source, for: entry.id)
        if entry === current { buildView(entry) }
        entry.generation += 1
        sort()
    }

    // MARK: Showing a tool

    private func activate() {
        let next = current(for: route)
        CrashGuard.setActive(next?.id)
        if let next, next.view == nil, next.library != nil, next.phase == .ready { buildView(next) }
        current = next
    }

    private func buildView(_ entry: ToolEntry) {
        guard let library = entry.library else { return }
        switch Compiler.load(library) {
        case .failure(let failure): entry.phase = .failed(failure.message)
        case .success(let box):
            // Each tool gets its own defaults, so plain @AppStorage survives reloads without key clashes.
            let defaults = UserDefaults(suiteName: "\(Bundle.main.bundleIdentifier ?? "shapeshift").tool.\(entry.id)") ?? .standard
            let view = NSHostingView(rootView: box.makeView()
                .defaultAppStorage(defaults)
                .tint(box.info.tint.color)
                .frame(maxWidth: .infinity, maxHeight: .infinity))
            view.sizingOptions = []
            entry.view = view
        }
    }

    // MARK: Actions

    /// Write a tool's source and take it live.
    func install(_ source: String, as id: String) throws {
        let url = Compiler.tools.appending(path: "\(id).swift")
        try source.write(to: url, atomically: true, encoding: .utf8)
        sync()
    }

    func trash(_ entry: ToolEntry) {
        History.record(entry.source, for: entry.id)
        try? FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        sync()
    }

    func matches(_ query: String) -> [ToolEntry] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return tools }
        return tools.compactMap { entry -> (ToolEntry, Int)? in
            score(entry.info, query).map { (entry, $0) }
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private func score(_ info: ToolInfo, _ query: String) -> Int? {
        let name = info.name.lowercased()
        if name.hasPrefix(query) { return 100 }
        if name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 90 }
        if name.contains(query) { return 80 }
        if info.keywords.contains(where: { $0.lowercased().hasPrefix(query) }) { return 70 }
        if query.count > 2, info.summary.lowercased().contains(query) { return 50 }
        var rest = name[...]
        for character in query {
            guard let hit = rest.firstIndex(of: character) else { return nil }
            rest = rest[rest.index(after: hit)...]
        }
        return 20
    }
}

/// Reports changes inside a folder within a few hundredths of a second.
final class FolderWatcher {
    private let onChange: () -> Void
    private var stream: FSEventStreamRef?

    init(_ folder: URL, onChange: @escaping () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info!).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.onChange() }
        }
        stream = FSEventStreamCreate(nil, callback, &context, [folder.path] as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.03,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }
}
