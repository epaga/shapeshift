import Foundation

/// Every version of a tool that ever ran, kept as plain files in `.history` next to the tools folder.
nonisolated enum History {
    struct Version: Identifiable, Equatable {
        let url: URL
        let date: Date
        var id: URL { url }
    }

    private static let root = Compiler.tools.deletingLastPathComponent().appending(path: ".history")

    static func versions(of id: String) -> [Version] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root.appending(path: id), includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url in
            Double(url.deletingPathExtension().lastPathComponent).map {
                Version(url: url, date: Date(timeIntervalSince1970: $0 / 1000))
            }
        }.sorted { $0.date > $1.date }
    }

    static func record(_ source: String, for id: String) {
        if let last = versions(of: id).first, (try? String(contentsOf: last.url, encoding: .utf8)) == source { return }
        let folder = root.appending(path: id)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? source.write(to: folder.appending(path: "\(Int(Date.now.timeIntervalSince1970 * 1000)).swift"),
                          atomically: true, encoding: .utf8)
    }

    // MARK: The app's own source

    private static let appSnapshot = Compiler.home.appending(path: ".history/_ShapeShift")
    private static let sources = Compiler.home.appending(path: "Sources")

    static var hasAppSnapshot: Bool { FileManager.default.fileExists(atPath: appSnapshot.path) }

    static func snapshotApp() throws {
        let files = FileManager.default
        try? files.removeItem(at: appSnapshot)
        try files.createDirectory(at: appSnapshot.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.copyItem(at: sources, to: appSnapshot)
    }

    static func restoreApp() throws {
        let files = FileManager.default
        guard hasAppSnapshot else { return }
        let incoming = Compiler.home.appending(path: ".restore-\(UUID().uuidString)")
        try files.copyItem(at: appSnapshot, to: incoming)
        _ = try files.replaceItemAt(sources, withItemAt: incoming)
    }
}
