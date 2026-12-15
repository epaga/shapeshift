import SwiftUI

/// A ShapeShift tool is just a SwiftUI view with a little metadata.
@MainActor
public protocol Tool: View {
    static var info: ToolInfo { get }
    init()
}

public struct ToolInfo: Codable, Equatable, Sendable {
    public var name: String
    public var icon: String
    public var tint: ToolTint
    public var summary: String
    public var keywords: [String]

    /// - Parameters:
    ///   - icon: an SF Symbol name.
    ///   - keywords: extra words that should find this tool in search.
    public init(name: String, icon: String, tint: ToolTint = .blue, summary: String = "", keywords: [String] = []) {
        self.name = name
        self.icon = icon
        self.tint = tint
        self.summary = summary
        self.keywords = keywords
    }
}

public enum ToolTint: String, Codable, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray

    public var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .gray: .gray
        }
    }
}

/// What a compiled tool hands to the app. Created by a generated entry point, never by tool code.
@MainActor
public final class ToolBox {
    public let info: ToolInfo
    public let makeView: @MainActor () -> AnyView

    init(info: ToolInfo, makeView: @escaping @MainActor () -> AnyView) {
        self.info = info
        self.makeView = makeView
    }

    public static func export<T: Tool>(_ type: T.Type) -> UnsafeMutableRawPointer {
        Unmanaged.passRetained(ToolBox(info: T.info) { AnyView(T()) }).toOpaque()
    }
}
